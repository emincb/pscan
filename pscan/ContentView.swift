import PScanKit
import SwiftUI

struct PortGroup: Identifiable {
    var id: Int { pid }
    let pid: Int
    let processName: String
    let directory: String?
    let ports: [PortInfo]

    var isTunnel: Bool { ports.count > 1 }
    var projectName: String? { ports.first?.projectName }

    static func from(_ ports: [PortInfo]) -> [PortGroup] {
        var seen = Set<Int>()
        var groups: [PortGroup] = []
        for port in ports {
            guard !seen.contains(port.pid) else { continue }
            seen.insert(port.pid)
            let siblings = ports.filter { $0.pid == port.pid }
            groups.append(PortGroup(
                pid: port.pid,
                processName: port.processName,
                directory: port.directory,
                ports: siblings.sorted { $0.port < $1.port }
            ))
        }
        return groups
    }
}

struct ContentView: View {
    var scanner: AppPortScanner
    @Binding var showAll: Bool

    private var visiblePorts: [PortInfo] {
        if showAll {
            return scanner.ports
        }
        return scanner.ports.filter { $0.directory != nil }
    }

    private var groups: [PortGroup] {
        PortGroup.from(visiblePorts)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("Active Ports")
                    .font(.headline)
                Spacer()
                Button {
                    scanner.scan()
                } label: {
                    if scanner.isScanning {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(scanner.isScanning)
                .keyboardShortcut("r", modifiers: .command)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if groups.isEmpty {
                Text(showAll ? "No active ports found" : "No dev servers running")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(groups) { group in
                            GroupRow(group: group, scanner: scanner)
                        }
                    }
                }
                .frame(maxHeight: 500)
            }

            Divider()

            // Footer
            HStack {
                Button {
                    SettingsWindow.open()
                } label: {
                    Image(systemName: "gearshape")
                    Text("Options")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .onAppear {
            scanner.startScanning()
        }
        .onDisappear {
            scanner.stopScanning()
        }
    }
}

struct GroupRow: View {
    let group: PortGroup
    var scanner: AppPortScanner
    @State private var isHovered = false
    @State private var confirmingKill = false
    @State private var killFailed = false
    @AppStorage("showKillButton") private var showKill = true
    @AppStorage("showFinderButton") private var showFinder = true
    @AppStorage("showTerminalButton") private var showTerminal = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header line: process info + action buttons
            HStack {
                if group.isTunnel {
                    tunnelHeader
                } else {
                    singlePortHeader
                }

                Spacer()

                if !confirmingKill {
                    actionButtons
                }
            }

            // Tunnel: port chips
            if group.isTunnel {
                WrappingHStack(items: group.ports) { port in
                    Button {
                        if let url = URL(string: "http://localhost:\(port.port)") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text(":\(String(port.port))")
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help("Open :(\(port.port)) in browser")
                }
            }

            // Kill confirmation
            if confirmingKill {
                killConfirmation
            }
        }
        .contentShape(Rectangle())
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isHovered ? Color.primary.opacity(0.05) : Color.clear)
        .cornerRadius(4)
        .onHover { isHovered = $0 }
        .contextMenu {
            if group.isTunnel {
                Button("Copy All Ports") {
                    let text = group.ports.map { String($0.port) }.joined(separator: ", ")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            } else {
                Button("Copy Port") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(group.ports[0].port), forType: .string)
                }
            }
            if let dir = group.directory {
                Button("Copy Directory") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(dir, forType: .string)
                }
            }
            Button("Copy PID") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(String(group.pid), forType: .string)
            }
        }
    }

    // MARK: - Subviews

    private var singlePortHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(":\(String(group.ports[0].port))")
                    .font(.system(.body, design: .monospaced, weight: .medium))
                if let projectName = group.projectName {
                    Text(projectName)
                        .font(.caption)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
            }
            subtitle
        }
    }

    private var tunnelHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(group.processName)
                    .font(.system(.body, weight: .medium))
                Text("tunnel · \(group.ports.count) ports")
                    .font(.caption)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.blue.opacity(0.15))
                    .foregroundStyle(.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            subtitle
        }
    }

    private var subtitle: some View {
        Group {
            if let dir = group.directory {
                let shortDir = dir.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                Text(group.isTunnel ? shortDir : "\(group.processName) · \(shortDir)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(group.processName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if !group.isTunnel {
            Button {
                if let url = URL(string: "http://localhost:\(group.ports[0].port)") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .help("Open in browser")
        }

        if let dir = group.directory {
            if showTerminal {
                Button {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    process.arguments = ["-a", "Terminal", dir]
                    try? process.run()
                } label: {
                    Image(systemName: "terminal")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Open in Terminal")
            }

            if showFinder {
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: dir))
                } label: {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Open in Finder")
            }
        }

        if showKill {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    confirmingKill = true
                    killFailed = false
                }
            } label: {
                Image(systemName: "xmark.circle")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help("Kill process")
        }
    }

    private var killConfirmation: some View {
        HStack(spacing: 8) {
            if group.directory == nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .font(.system(size: 10))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(killFailed ? "Failed to kill process" : "Kill \(group.processName) (PID \(group.pid))?")
                    .font(.caption)
                    .foregroundStyle(killFailed ? .red : .secondary)
                if group.isTunnel && !killFailed {
                    Text("All \(group.ports.count) ports will be closed")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Cancel") {
                withAnimation(.easeInOut(duration: 0.15)) {
                    confirmingKill = false
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            if !killFailed {
                Button("Kill") {
                    scanner.kill(port: group.ports[0]) { success in
                        if success {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                confirmingKill = false
                            }
                        } else {
                            killFailed = true
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .font(.caption)
                .controlSize(.small)
            }
        }
    }
}

// Simple wrapping layout for port chips
struct WrappingHStack<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(items) { item in
                content(item)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = computeRows(proposal: proposal, subviews: subviews)
        var height: CGFloat = 0
        for (i, row) in rows.enumerated() {
            let rowHeight = row.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0
            height += rowHeight
            if i > 0 { height += spacing }
        }
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(proposal: proposal, subviews: subviews)
        var y = bounds.minY
        for (i, row) in rows.enumerated() {
            if i > 0 { y += spacing }
            var x = bounds.minX
            let rowHeight = row.map { subviews[$0].sizeThatFits(.unspecified).height }.max() ?? 0
            for idx in row {
                let size = subviews[idx].sizeThatFits(.unspecified)
                subviews[idx].place(at: CGPoint(x: x, y: y), proposal: .init(width: size.width, height: size.height))
                x += size.width + spacing
            }
            y += rowHeight
        }
    }

    private func computeRows(proposal: ProposedViewSize, subviews: Subviews) -> [[Int]] {
        let maxWidth = proposal.width ?? .infinity
        var rows: [[Int]] = [[]]
        var rowWidth: CGFloat = 0
        for (i, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty && rowWidth + spacing + size.width > maxWidth {
                rows.append([])
                rowWidth = 0
            }
            if rowWidth > 0 { rowWidth += spacing }
            rowWidth += size.width
            rows[rows.count - 1].append(i)
        }
        return rows
    }
}
