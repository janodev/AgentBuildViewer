import Foundation

/// The Git checkout a task works in.
public struct Project: Equatable, Sendable {
    public let name: String
    /// The checkout's folder name, when it is a linked worktree of `name`.
    public let worktree: String?

    public init(name: String, worktree: String?) {
        self.name = name
        self.worktree = worktree
    }

    /// Finds the checkout that contains `directory`. Outside Git, the folder itself names the project.
    init?(containing directory: String) {
        let start = URL(filePath: directory, directoryHint: .isDirectory).standardizedFileURL
        var folder = start
        while folder.path() != "/" {
            let git = folder.appending(path: ".git")
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path(percentEncoded: false), isDirectory: &isDirectory) {
                let main = isDirectory.boolValue ? nil : Self.mainCheckout(linkedFrom: git)
                self.init(name: main ?? folder.lastPathComponent, worktree: main == nil ? nil : folder.lastPathComponent)
                return
            }
            folder.deleteLastPathComponent()
        }
        guard start.path() != "/" else { return nil }
        self.init(name: start.lastPathComponent, worktree: nil)
    }

    /// A worktree's `.git` file points at `<main checkout>/.git/worktrees/<name>`. A submodule's
    /// points into `.git/modules`, and stays a project of its own.
    private static func mainCheckout(linkedFrom file: URL) -> String? {
        guard let text = try? String(contentsOf: file, encoding: .utf8), text.hasPrefix("gitdir: "),
              let marker = text.range(of: "/.git/worktrees/") else { return nil }
        return text[..<marker.lowerBound].split(separator: "/").last.map(String.init)
    }
}
