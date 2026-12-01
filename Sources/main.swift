// One binary: a CLI when given a command, the app when opened from Finder.
import Foundation

let args = CommandLine.arguments
let commands: Set<String> = ["summary", "reports", "report", "coverage", "collect", "ui-data", "policies", "labels", "device", "check", "agents", "overlap", "evidence", "ondemand", "help", "-h", "--help"]
if args.count > 1, commands.contains(args[1]) {
    runCLI(args)
} else if isatty(STDOUT_FILENO) != 0 && args.count == 1 {
    // Typed in a terminal with no command. Finder launches have no terminal.
    print(usage)
} else {
    runApp()
}
