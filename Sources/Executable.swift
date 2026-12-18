import Foundation
import Darwin

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

func attributes(_ file: URL) throws -> stat {
    var s = stat()
    guard lstat(file.path, &s) == 0 else {
        throw Problem("\(file.lastPathComponent) — \(String(cString: strerror(errno)))")
    }
    return s
}

extension stat {
    var regular: Bool { st_mode & S_IFMT == S_IFREG }
    var folder: Bool { st_mode & S_IFMT == S_IFDIR }
    var link: Bool { st_mode & S_IFMT == S_IFLNK }
    var privileged: Bool { regular && st_mode & (S_ISUID | S_ISGID) != 0 }
    func sameFile(as other: stat) -> Bool {
        st_dev == other.st_dev && st_ino == other.st_ino &&
        st_ctimespec.tv_sec == other.st_ctimespec.tv_sec &&
        st_ctimespec.tv_nsec == other.st_ctimespec.tv_nsec
    }
}

func version(_ text: String) -> OperatingSystemVersion {
    let parts = text.split(separator: ".").map { Int($0) ?? 0 } + [0, 0, 0]
    return OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])
}

struct Slice {
    let cpu: UInt32
    let commands: Data
    var arch: String {
        switch cpu {
        case 0x0100000c: return "arm64"
        case 0x01000007: return "x86_64"
        default: return "unsupported CPU"
        }
    }

    func check(at binary: URL) throws -> [String] {
        var deps = [String](), paths = [String]()
        var pos = 0
        while pos < commands.count {
            guard let cmd = commands.word(pos), let len = commands.word(pos+4),
                  len >= 8, pos + Int(len) <= commands.count else { throw Problem("Damaged Mach-O load commands.") }
            let end = pos + Int(len)
            if cmd == 0x32 || cmd == 0x24 { // LC_BUILD_VERSION, LC_VERSION_MIN_MACOSX
                if cmd == 0x32, let platform = commands.word(pos + 8), ![1,6].contains(platform) {
                    throw Problem("This executable was built for a different platform. Get the Mac version.")
                }
                if let min = commands.word(pos + (cmd == 0x32 ? 12 : 8)) {
                    let required = "\(min >> 16).\((min >> 8) & 255).\(min & 255)"
                    if !ProcessInfo.processInfo.isOperatingSystemAtLeast(version(required)) {
                        throw Problem("This binary needs macOS \(required) or newer.")
                    }
                }
            }
            if [0xc, 0x8000001f, 0x8000001c].contains(cmd),
               let offset = commands.word(pos+8), offset < len {
                let string = String(decoding: commands[(pos+Int(offset))..<end].prefix { $0 != 0 }, as: UTF8.self)
                if cmd == 0x8000001c { paths.append(string) } else { deps.append(string) }
            }
            pos = end
        }
        let base = binary.deletingLastPathComponent().path
        func expand(_ path: String) -> String {
            path.replacingOccurrences(of: "@executable_path", with: base)
                .replacingOccurrences(of: "@loader_path", with: base)
        }
        let missing = deps.filter { dep in
            let candidates = dep.hasPrefix("@rpath/") ? paths.map { $0 + dep.dropFirst(6) } : [dep]
            return !candidates.map(expand).contains {
                $0.hasPrefix("/System/") || $0.hasPrefix("/usr/lib/") || FileManager.default.fileExists(atPath: $0)
            }
        }
        return missing.map { "Couldn’t locate \($0). Check the app’s libraries." }
    }
}

private extension Data {
    func word(_ i: Int, big: Bool = false) -> UInt32? {
        guard i >= 0, i <= count - 4 else { return nil }
        let word = withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self) }
        return big ? word.bigEndian : word.littleEndian
    }
}

enum Executable {
    case script(String, Bool)
    case mach([Slice])
    case library

    var runnable: Bool { if case .library = self { return false }; return true }

    // Read just the headers. Never load code from the selected file into our process.
    static func read(_ file: URL, full: Bool = false) -> Executable? {
        guard let info = try? attributes(file), info.regular, info.st_size > 3,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        func bytes(_ offset: UInt64, _ count: Int) -> Data? {
            guard offset < UInt64(info.st_size), (try? handle.seek(toOffset: offset)) != nil else { return nil }
            return try? handle.read(upToCount: count)
        }
        guard let head = bytes(0, 4096), let magic = head.word(0, big: true) else { return nil }
        if head.starts(with: [35,33]) {
            let line = head.dropFirst(2).prefix { $0 != 10 }
            guard !line.contains(0), let name = String(bytes: line, encoding: .utf8)?.split(whereSeparator: { $0.isWhitespace }).first,
                  name.hasPrefix("/") else { return nil }
            return .script(String(name), line.last == 13)
        }

        var offsets: [UInt64] = [0]
        if magic == 0xcafebabe || magic == 0xcafebabf {
            guard let count = head.word(4, big: true), (1...64).contains(count) else { return nil }
            let wide = magic == 0xcafebabf
            offsets = (0..<Int(count)).compactMap { i in
                let field = 16 + i * (wide ? 32 : 20)
                guard let hi = head.word(field, big: true) else { return nil }
                if wide, let lo = head.word(field+4, big: true) { return UInt64(hi) << 32 | UInt64(lo) }
                return UInt64(hi)
            }
        } else if magic != 0xcffaedfe { return nil }
        var slices: [Slice] = []
        for offset in offsets {
            guard let h = offset == 0 ? head : bytes(offset, 32), h.word(0) == 0xfeedfacf,
                  let cpu = h.word(4), let type = h.word(12),
                  let length = h.word(20), length > 0, length <= 8_388_608,
                  offset + 32 + UInt64(length) <= UInt64(info.st_size) else { return nil }
            if type == 6 || type == 8 { return .library }
            guard type == 2 else { return nil }
            let commands = full ? bytes(offset + 32, Int(length)) : Data()
            guard let commands, !full || commands.count == Int(length) else { return nil }
            slices.append(Slice(cpu: cpu, commands: commands))
        }
        return slices.isEmpty ? nil : .mach(slices)
    }

    func diagnose(_ file: URL) throws -> [String] {
        switch self {
        case .library: throw Problem("Choose the executable instead of its library.")
        case .script(let interpreter, _):
            guard FileManager.default.isExecutableFile(atPath: interpreter) else {
                throw Problem("The script needs \(interpreter). Install its interpreter first.")
            }
            return ["Found \(interpreter)."]
        case .mach(let slices):
            #if arch(arm64)
            let supported = ["arm64", "x86_64"]
            #else
            let supported = ["x86_64"]
            #endif
            guard let slice = supported.compactMap({ arch in slices.first { $0.arch == arch } }).first else {
                throw Problem("This CPU can’t run the selected binary. Get a compatible Mac build.")
            }
            var notes = ["Checked \(slice.arch) load commands."]
            if slice.arch != supported.first { notes.append("Intel build. You’ll need Rosetta on Apple silicon.") }
            return try notes + slice.check(at: file)
        }
    }
}

struct Target {
    let url: URL
    let original: stat
    let binary: URL
    let originalBinary: stat
    let bundle: Bool
    let plist: [String: Any]
    let correctName: Bool
    var script: Bool {
        if case .script = Executable.read(binary) { return true }
        return false
    }
    var id: String? { plist["CFBundleIdentifier"] as? String }
    var infoFile: URL { url.appendingPathComponent("Contents/Info.plist") }
    var resetID: String? {
        guard let id, id.count < 200, !id.lowercased().hasPrefix("com.apple."),
              id.lowercased() != "xyz.k8i.appunfucker",
              id.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z"#, options: .regularExpression) != nil else { return nil }
        return id
    }

    init(_ input: URL) throws {
        guard input.isFileURL else { throw Problem("Choose a local file.") }
        let raw = input.standardizedFileURL
        let url = raw.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(raw.lastPathComponent)
        let info = try attributes(url)
        let protected = ["/System/", "/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/Library/Apple/"]
        guard !info.link, !info.privileged, !(info.regular && info.st_nlink > 1), !protected.contains(where: { url.path.hasPrefix($0) }),
              url != Bundle.main.bundleURL, !url.path.lowercased().contains(".app/contents/") else {
            throw Problem("Choose a standalone, non-system executable or its enclosing app. Links and privileged files are excluded.")
        }
        self.url = url
        original = info
        bundle = info.folder
        if info.folder && url.pathExtension.lowercased() == "app" {
            let contents = url.appendingPathComponent("Contents")
            let path = contents.appendingPathComponent("Info.plist")
            let dir = contents.appendingPathComponent("MacOS")
            guard try attributes(contents).folder, try attributes(path).regular, try attributes(path).st_size < 16_777_216, try attributes(dir).folder,
                  let dict = try PropertyListSerialization.propertyList(from: Data(contentsOf: path), format: nil) as? [String:Any] else {
                throw Problem("Missing or invalid Contents/Info.plist or Contents/MacOS.")
            }
            plist = dict
            let name = dict["CFBundleExecutable"] as? String ?? ""
            guard !name.contains("/"), !name.contains("\0"), name != ".", name != ".." else {
                throw Problem("Unsafe CFBundleExecutable in Info.plist.")
            }
            let declared = dir.appendingPathComponent(name)
            if !name.isEmpty, Executable.read(declared)?.runnable == true {
                binary = declared
                correctName = true
            } else {
                let choices = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                    .filter { Executable.read($0)?.runnable == true }
                guard choices.count == 1 else {
                    throw Problem("Can’t identify the main executable in Contents/MacOS. Get a fresh copy of the app.")
                }
                binary = choices[0]
                correctName = false
            }
        } else if info.regular, Executable.read(url)?.runnable == true {
            binary = url
            plist = [:]
            correctName = true
        } else {
            throw Problem("Choose a Mac .app, a 64-bit Mach-O executable, or a script with a #! interpreter line. It can be missing its execute bit.")
        }
        originalBinary = try attributes(binary)
        guard !originalBinary.privileged else { throw Problem("Can’t modify privileged binaries.") }
    }

    func recheck() throws {
        let now = try Target(url)
        guard original.sameFile(as: now.original), originalBinary.sameFile(as: now.originalBinary), id == now.id, binary == now.binary,
              correctName == now.correctName else { throw Problem("The target changed. Choose it again.") }
    }
}
