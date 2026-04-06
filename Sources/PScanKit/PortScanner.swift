import Foundation

public struct PortInfo: Identifiable, Sendable {
    public var id: Int { port }
    public let port: Int
    public let processName: String
    public let pid: Int
    public let directory: String?

    public var projectName: String? {
        guard let directory else { return nil }
        return URL(fileURLWithPath: directory).lastPathComponent
    }
}

public final class PortScanner: Sendable {
    public init() {}

    public func fetchPorts(includeAll: Bool = false, excludedPIDs: Set<Int> = []) -> [PortInfo] {
        let currentUser = NSUserName()
        let task = Process()
        let pipe = Pipe()

        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-iTCP", "-sTCP:LISTEN", "-n", "-P", "-u", currentUser]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()

            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8) else { return [] }

            let lines = output.components(separatedBy: "\n").dropFirst()
            var seen = Set<Int>()
            var entries: [(processName: String, pid: Int, port: Int)] = []

            for line in lines {
                let columns = line.split(separator: " ", omittingEmptySubsequences: true)
                guard columns.count >= 9 else { continue }

                let processName = String(columns[0])
                let pid = Int(columns[1]) ?? 0
                if excludedPIDs.contains(pid) { continue }

                var nameField: String?
                for i in 8..<columns.count {
                    let col = String(columns[i])
                    if let colonIdx = col.lastIndex(of: ":"),
                       Int(col[col.index(after: colonIdx)...]) != nil {
                        nameField = col
                        break
                    }
                }
                guard let nameField else { continue }

                if let colonIndex = nameField.lastIndex(of: ":") {
                    let portStr = nameField[nameField.index(after: colonIndex)...]
                    if let port = Int(portStr), !seen.contains(port) {
                        seen.insert(port)
                        entries.append((processName, pid, port))
                    }
                }
            }

            let dirMap = batchWorkingDirectories(for: entries.map(\.pid))

            var results: [PortInfo] = []
            for entry in entries {
                let dir = dirMap[entry.pid]
                let isProject = dir != nil && dir != "/" && !Self.isSystemPath(dir!)
                results.append(PortInfo(
                    port: entry.port,
                    processName: entry.processName,
                    pid: entry.pid,
                    directory: isProject ? dir : nil
                ))
            }

            if !includeAll {
                results = results.filter { $0.directory != nil }
            }

            return results.sorted { a, b in
                if (a.directory != nil) != (b.directory != nil) {
                    return a.directory != nil
                }
                return a.port < b.port
            }
        } catch {
            return []
        }
    }

    private static let systemPrefixes = [
        "/Library/",
        "/System/",
        "/usr/",
        "/var/",
        "/private/",
        "/Applications/",
    ]

    public static func isSystemPath(_ path: String) -> Bool {
        let homeLibrary = NSHomeDirectory() + "/Library/"
        if path.hasPrefix(homeLibrary) { return true }
        return systemPrefixes.contains { path.hasPrefix($0) }
    }

    private func batchWorkingDirectories(for pids: [Int]) -> [Int: String] {
        let uniquePIDs = Array(Set(pids))
        guard !uniquePIDs.isEmpty else { return [:] }

        let pidArg = uniquePIDs.map(String.init).joined(separator: ",")
        let task = Process()
        let pipe = Pipe()

        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-p", pidArg, "-a", "-d", "cwd", "-Fn"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8) else { return [:] }

            var result: [Int: String] = [:]
            var currentPID: Int?

            for line in output.components(separatedBy: "\n") {
                if line.hasPrefix("p") {
                    currentPID = Int(line.dropFirst())
                } else if line.hasPrefix("n/"), let pid = currentPID {
                    result[pid] = String(line.dropFirst())
                }
            }

            return result
        } catch {
            return [:]
        }
    }

    public static func workingDirectory(for pid: Int) -> String? {
        let task = Process()
        let pipe = Pipe()

        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-p", String(pid), "-a", "-d", "cwd", "-Fn"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8) else { return nil }

            for line in output.components(separatedBy: "\n") {
                if line.hasPrefix("n/") {
                    return String(line.dropFirst())
                }
            }
        } catch {}

        return nil
    }
}
