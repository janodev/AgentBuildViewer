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

    /// The command as it can be pasted into a shell, with the executable's folder dropped and the
    /// home folder abbreviated. A long one has a line for each option, so that none is split.
    static func text(_ arguments: [String], home: String = NSHomeDirectory()) -> String {
        guard let executable = arguments.first else { return "" }
        let words = arguments.dropFirst().map { quoted($0, home: home) }
        let line = ([name(executable)] + words).joined(separator: " ")
        guard line.count > 40 else { return line }
        return words.reduce(name(executable)) { $0 + ($1.hasPrefix("-") ? " \\\n  " : " ") + $1 }
    }

    /// The task's label or, without one, the executable and its subcommands.
    static func title(_ arguments: [String], label: String?, project: String?) -> String {
        // `agentbuild run` writes this label when it was given none.
        if let label, label != "agentbuild command" { return label }
        guard let executable = arguments.first else { return "Unknown task" }
        var words = [name(executable)] + arguments.dropFirst().prefix(2).prefix { !$0.hasPrefix("-") }.map(name)
        if words.count > 1, words[0] == "agentbuild" {
            // `agentbuild example build` runs Example's adapter, which calls its work "Example build" as
            // soon as it has a lease to put a label on. A task should not change its name on the way.
            words.removeFirst()
            if let project, project.lowercased() == words[0].lowercased() { words[0] = project }
        }
        return words.joined(separator: " ")
    }

    static func name(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private static func quoted(_ argument: String, home: String) -> String {
        guard argument == home || argument.hasPrefix(home + "/") else { return quoted(argument) }
        // A shell only expands a tilde outside quotes.
        let rest = argument.dropFirst(home.count + 1)
        return argument == home ? "~" : "~/" + (rest.isEmpty ? "" : quoted(String(rest)))
    }

    private static func quoted(_ argument: String) -> String {
        let safe = !argument.isEmpty && !argument.hasPrefix("~")
            && argument.allSatisfy { $0.isLetter || $0.isNumber || "~/._-=:,@%+".contains($0) }
        return safe ? argument : "'" + argument.replacing("'", with: #"'\''"#) + "'"
    }
}
