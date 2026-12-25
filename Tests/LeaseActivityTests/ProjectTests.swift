import Foundation
@testable import LeaseActivity
import Testing

struct ProjectTests {
    @Test func aCheckoutIsFoundFromItsSubfolders() throws {
        try withFolder { root in
            try create(root, "App/.git/HEAD", "App/Tools/Build/file")
            #expect(Project(containing: root + "/App/Tools/Build") == Project(name: "App", worktree: nil))
        }
    }

    @Test func aLinkedWorktreeIsNamedAfterItsMainCheckout() throws {
        try withFolder { root in
            try create(root, "login/.git", content: "gitdir: /Users/me/App/.git/worktrees/login\n")
            #expect(Project(containing: root + "/login") == Project(name: "App", worktree: "login"))
        }
    }

    @Test func aSubmoduleIsAProjectOfItsOwn() throws {
        try withFolder { root in
            try create(root, "App/mk/.git", content: "gitdir: ../.git/modules/mk\n")
            #expect(Project(containing: root + "/App/mk") == Project(name: "mk", worktree: nil))
        }
    }

    @Test func outsideGitTheFolderNamesTheProject() throws {
        try withFolder { root in
            try create(root, "scratch/file")
            #expect(Project(containing: root + "/scratch") == Project(name: "scratch", worktree: nil))
        }
        #expect(Project(containing: "/") == nil)
    }

    private func create(_ root: String, _ paths: String..., content: String = "") throws {
        for path in paths {
            let file = URL(filePath: root).appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: file)
        }
    }

    private func withFolder(_ body: (String) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "project-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root.path(percentEncoded: false))
    }
}
