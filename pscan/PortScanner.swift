import AppKit
import Foundation
import Observation
import PScanKit

@Observable
final class AppPortScanner {
    var ports: [PortInfo] = []
    var isScanning = false
    private var timer: Timer?
    private let scanner = PortScanner()

    func startScanning() {
        guard timer == nil else { return }
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.scan()
        }
    }

    func stopScanning() {
        timer?.invalidate()
        timer = nil
    }

    func scan() {
        isScanning = true
        let guiPIDs = Set(
            NSWorkspace.shared.runningApplications
                .filter { $0.bundleIdentifier != nil }
                .map { Int($0.processIdentifier) }
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let results = self.scanner.fetchPorts(includeAll: true, excludedPIDs: guiPIDs)
            DispatchQueue.main.async {
                self.ports = results
                self.isScanning = false
            }
        }
    }

    func kill(port: PortInfo, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/kill")
            process.arguments = [String(port.pid)]
            do {
                try process.run()
                process.waitUntilExit()
                let success = process.terminationStatus == 0
                DispatchQueue.main.async {
                    if success { self?.scan() }
                    completion(success)
                }
            } catch {
                DispatchQueue.main.async { completion(false) }
            }
        }
    }
}
