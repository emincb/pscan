import Foundation
import PScanKit

func printUsage() {
    print("Usage: pscan [options]")
    print("")
    print("Options:")
    print("  -a, --all       Show all ports (including system services)")
    print("  -j, --json      Output as JSON")
    print("  -k, --kill PORT Kill the process on the given port")
    print("  -9, --force     Force kill (SIGKILL) instead of SIGTERM")
    print("  -v, --version   Show version")
    print("  -h, --help      Show this help")
    print("")
}

struct CLIPortOutput: Encodable {
    let port: Int
    let process: String
    let pid: Int
    let directory: String?
    let project: String?

    init(from info: PortInfo) {
        self.port = info.port
        self.process = info.processName
        self.pid = info.pid
        self.directory = info.directory
        self.project = info.projectName
    }
}

let args = CommandLine.arguments.dropFirst()
let scanner = PortScanner()

var showAll = false
var jsonOutput = false
var killPort: Int?
var forceKill = false

var argIterator = args.makeIterator()
while let arg = argIterator.next() {
    switch arg {
    case "-a", "--all":
        showAll = true
    case "-j", "--json":
        jsonOutput = true
    case "-k", "--kill":
        guard let next = argIterator.next(), let port = Int(next) else {
            print("Error: --kill requires a port number")
            exit(1)
        }
        killPort = port
    case "-9", "--force":
        forceKill = true
    case "-v", "--version":
        print("pscan 1.0.0")
        exit(0)
    case "-h", "--help":
        printUsage()
        exit(0)
    default:
        print("Unknown option: \(arg)")
        printUsage()
        exit(1)
    }
}

// Kill mode
if let killPort {
    guard let target = scanner.fetchPorts(includeAll: true).first(where: { $0.port == killPort }) else {
        print("No process found on port \(killPort)")
        exit(1)
    }

    let signal = forceKill ? "SIGKILL" : "SIGTERM"
    print("Kill \(target.processName) (PID: \(target.pid)) on :\(target.port) with \(signal)? [y/N] ", terminator: "")
    fflush(stdout)

    if let answer = readLine()?.lowercased(), answer == "y" || answer == "yes" {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/kill")
        task.arguments = forceKill ? ["-9", String(target.pid)] : [String(target.pid)]
        do {
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus == 0 {
                print("Killed.")
            } else {
                print("Failed to kill process (exit code \(task.terminationStatus)).")
                exit(1)
            }
        } catch {
            print("Error: \(error.localizedDescription)")
            exit(1)
        }
    } else {
        print("Cancelled.")
    }
    exit(0)
}

let ports = scanner.fetchPorts(includeAll: showAll)

// JSON output
if jsonOutput {
    let items = ports.map { CLIPortOutput(from: $0) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(items),
       let json = String(data: data, encoding: .utf8) {
        print(json)
    }
    exit(0)
}

// Table output
if ports.isEmpty {
    print(showAll ? "No active ports found." : "No dev servers running.")
    exit(0)
}

func pad(_ str: String, to width: Int) -> String {
    str.count >= width ? str : str + String(repeating: " ", count: width - str.count)
}

print("\(pad("PORT", to: 8))\(pad("PROCESS", to: 14))\(pad("PROJECT", to: 22))DIRECTORY")
print(String(repeating: "─", count: 72))

for port in ports {
    let project = port.projectName ?? "–"
    let dir = port.directory
        .map { $0.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
        ?? "–"
    print("\(pad(":\(port.port)", to: 8))\(pad(port.processName, to: 14))\(pad(project, to: 22))\(dir)")
}
