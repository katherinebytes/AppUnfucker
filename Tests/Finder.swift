import AppKit

let workspace = NSWorkspace.shared
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let handlers = workspace.urlsForApplications(toOpen: url)
let installed = handlers.filter { $0.lastPathComponent == "App Unfucker.app" }
print("Open With:", installed.map(\.path))
print("Default:", workspace.urlForApplication(toOpen: url)?.lastPathComponent ?? "none")
guard installed.contains(where: { $0.path == "/Applications/App Unfucker.app" }) else { exit(1) }
