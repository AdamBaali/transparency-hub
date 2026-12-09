// One binary: a CLI when given a command, the app when opened from Finder.
import Foundation

let args = CommandLine.arguments
let commands: Set<String> = ["summary", "reports", "report", "coverage", "collect", "ui-data", "agents", "overlap", "changes", "evidence", "ondemand", "app", "gui", "version", "-v", "--version", "help", "-h", "--help"]
if args.count > 1, commands.contains(args[1]) {
    runCLI(args)
} else if getppid() == 1 {
    // Finder and `open` start apps through launchd. Anything else is a shell or a script.
    runApp()
} else if args.count > 1, !args[1].hasPrefix("-") {
    FileHandle.standardError.write(Data("thub: unknown command \"\(args[1])\". Run thub help to see every command.\n".utf8))
    exit(1)
} else {
    print(usage)
    exit(args.count > 1 ? 1 : 0)
}
