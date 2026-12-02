// One binary: a CLI when given a command, the app when opened from Finder.
import Foundation

let args = CommandLine.arguments
let commands: Set<String> = ["summary", "reports", "report", "coverage", "collect", "ui-data", "agents", "overlap", "evidence", "ondemand", "app", "gui", "version", "-v", "--version", "help", "-h", "--help"]
if args.count > 1, commands.contains(args[1]) {
    runCLI(args)
} else if getppid() == 1 {
    // Finder and `open` start apps through launchd. Anything else is a shell or a script.
    runApp()
} else {
    print(usage)
    exit(args.count > 1 ? 1 : 0)
}
