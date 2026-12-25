import Foundation

/// Readable forms of a task's command line.
enum CommandText {
    /// The command a person asked for. `agentlease run … -- swift build` is a request to run `swift build`.
    static func requested(_ arguments: [String]) -> [String] {
        guard let tool = arguments.first.map(name), ["agentbuild", "agentlease"].contains(tool),
              let separator = arguments.firstIndex(of: "--"), separator + 1 < arguments.count
        else { return arguments }
        return Array(arguments[(separator + 1)...])
    }

    /// One shell-style line, with the executable's folder dropped and the home folder abbreviated.
    static func line(_ arguments: [String], home: String = NSHomeDirectory()) -> String {
        guard let executable = arguments.first else { return "" }
        return ([name(executable)] + arguments.dropFirst().map { quoted(abbreviated($0, home: home)) })
            .joined(separator: " ")
    }

    /// A short title for a task without a label: the executable and its subcommands.
    static func title(_ arguments: [String]) -> String {
        guard let executable = arguments.first else { return "Unknown task" }
        let words = arguments.dropFirst().prefix(2).prefix { !$0.hasPrefix("-") }.map(name)
        return ([name(executable)] + words).joined(separator: " ")
    }

    static func abbreviated(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    private static func name(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private static func quoted(_ argument: String) -> String {
        let safe = !argument.isEmpty && argument.allSatisfy { $0.isLetter || $0.isNumber || "~/._-=:,@%+".contains($0) }
        return safe ? argument : "'" + argument.replacing("'", with: #"'\''"#) + "'"
    }
}
