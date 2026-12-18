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

    struct Imports {
        var libraries = [String]()
        var paths = [String]()
    }

    func imports() throws -> Imports {
        var result = Imports()
        var pos = 0
        let damaged = Problem("Damaged Mach-O load commands.")
        while pos < commands.count {
            guard let cmd = commands.word(pos), let len = commands.word(pos + 4),
                  len >= 8, pos + Int(len) <= commands.count else { throw damaged }
            let end = pos + Int(len)
            switch cmd {
            case 0x32, 0x24: // LC_BUILD_VERSION, LC_VERSION_MIN_MACOSX
                guard len >= (cmd == 0x32 ? 24 : 16) else { throw damaged }
                if cmd == 0x32, let platform = commands.word(pos + 8), ![1,6].contains(platform) {
                    throw Problem("This executable was built for a different platform. Get the Mac version.")
                }
                guard let min = commands.word(pos + (cmd == 0x32 ? 12 : 8)) else { throw damaged }
                let required = "\(min >> 16).\((min >> 8) & 255).\(min & 255)"
                if !ProcessInfo.processInfo.isOperatingSystemAtLeast(version(required)) {
                    throw Problem("This binary needs macOS \(required) or newer.")
                }
            case 0xc, 0x8000001f, 0x80000023, 0x8000001c: // load, re-export, upward, rpath. Weak imports are optional.
                let path = cmd == 0x8000001c
                let header: UInt32 = path ? 12 : 24
                guard len > header, let offset = commands.word(pos + 8), offset >= header, offset < len else { throw damaged }
                let bytes = commands[(pos + Int(offset))..<end]
                guard let nul = bytes.firstIndex(of: 0), nul > bytes.startIndex,
                      let name = String(bytes: bytes[..<nul], encoding: .utf8) else { throw damaged }
                if path { result.paths.append(name) } else { result.libraries.append(name) }
            default: break
            }
            pos = end
        }
        return result
    }
}

private extension Data {
    func word(_ i: Int, big: Bool = false) -> UInt32? {
        guard i >= 0, i <= count - 4 else { return nil }
        let word = withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self) }
        return big ? word.bigEndian : word.littleEndian
    }
}

struct ScriptHeader {
    let interpreter: String
    let arguments: [String]
    let hasBOM: Bool
    let crlf: Bool

    init?(_ data: Data) {
        hasBOM = data.starts(with: [0xef, 0xbb, 0xbf])
        let header = data.dropFirst(hasBOM ? 3 : 0)
        guard header.starts(with: [35, 33]) else { return nil }
        let line = header.dropFirst(2).prefix { $0 != 10 }
        guard line.count < 1024, !line.contains(0), let text = String(bytes: line, encoding: .utf8) else { return nil }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let path = words.first, path.hasPrefix("/") else { return nil }
        interpreter = path
        arguments = Array(words.dropFirst())
        crlf = line.last == 13
    }
}

enum Executable {
    case script(ScriptHeader)
    case mach([Slice])
    case library([Slice])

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
        if let header = ScriptHeader(head) { return .script(header) }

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
        var library: Bool?
        var budget = 16 * 1024 * 1024
        for offset in offsets {
            guard let h = offset == 0 ? head : bytes(offset, 32), h.word(0) == 0xfeedfacf,
                  let cpu = h.word(4), let type = h.word(12),
                  let length = h.word(20), length > 0, length <= 8_388_608,
                  offset + 32 + UInt64(length) <= UInt64(info.st_size) else { return nil }
            let isLibrary = type == 6 || type == 8
            guard (type == 2 || isLibrary), library == nil || library == isLibrary,
                  Int(length) <= budget else { return nil }
            budget -= Int(length)
            library = isLibrary
            let commands = full ? bytes(offset + 32, Int(length)) : Data()
            guard let commands, !full || commands.count == Int(length) else { return nil }
            slices.append(Slice(cpu: cpu, commands: commands))
        }
        guard let library else { return nil }
        return library ? .library(slices) : .mach(slices)
    }

    var preferredSlice: Slice? {
        guard case .mach(let slices) = self else { return nil }
        #if arch(arm64)
        if let native = slices.first(where: { $0.arch == "arm64" }) { return native }
        #endif
        return slices.first { $0.arch == "x86_64" }
    }
}

struct Target {
    let url: URL
    let original: stat
    let binary: URL
    let originalBinary: stat
    let originalInfo: stat?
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
            guard try attributes(contents).folder else { throw Problem("Missing or invalid Contents folder.") }
            let metadata = try attributes(path)
            guard metadata.regular, metadata.st_size < 16_777_216, try attributes(dir).folder,
                  let dict = try PropertyListSerialization.propertyList(from: Data(contentsOf: path), format: nil) as? [String:Any] else {
                throw Problem("Missing or invalid Contents/Info.plist or Contents/MacOS.")
            }
            originalInfo = metadata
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
            originalInfo = nil
            binary = url
            plist = [:]
            correctName = true
        } else {
            throw Problem("Choose a Mac .app, a 64-bit Mach-O executable, or a script with a #! interpreter line. It can be missing its execute bit.")
        }
        originalBinary = try attributes(binary)
        guard !originalBinary.privileged else { throw Problem("Can’t modify privileged binaries.") }
    }

    // The Open panel can update directory metadata after delivering an app URL.
    // Take a new snapshot before showing the review. Once shown, require the exact snapshot.
    func snapshotForReview() throws -> Target {
        let now = try Target(url)
        let dir = now.original
        let sameDirectory = bundle && dir.folder && original.st_dev == dir.st_dev && original.st_ino == dir.st_ino
            && original.st_uid == dir.st_uid && original.st_gid == dir.st_gid && original.st_mode == dir.st_mode
            && original.st_size == dir.st_size && original.st_mtimespec.tv_sec == dir.st_mtimespec.tv_sec
            && original.st_mtimespec.tv_nsec == dir.st_mtimespec.tv_nsec
        guard original.sameFile(as: dir) || sameDirectory,
              originalBinary.sameFile(as: now.originalBinary), id == now.id, binary == now.binary,
              correctName == now.correctName else { throw Problem("\(url.lastPathComponent) changed. Choose it again.") }
        if let old = originalInfo {
            guard let current = now.originalInfo, old.sameFile(as: current) else { throw Problem("Info.plist changed. Choose the app again.") }
        }
        return now
    }

    func recheck() throws {
        let now = try snapshotForReview()
        guard original.sameFile(as: now.original) else { throw Problem("The metadata on \(url.lastPathComponent) changed after review. Choose it again.") }
    }
}
