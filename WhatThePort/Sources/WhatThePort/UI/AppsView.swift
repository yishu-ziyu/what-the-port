import SwiftUI

enum ProcessList: Equatable {
    case system
    case background

    var title: String {
        L10n.text(self == .system ? "System processes" : "Background processes")
    }

    func summary(in snapshot: AppMemorySnapshot) -> ProcessMemory {
        self == .system ? snapshot.system : snapshot.background
    }
}

/// Memory for open apps and their helpers, other processes, and dev servers.
struct AppsView: View {
    @ObservedObject var monitor: ServerMonitor
    let back: () -> Void
    let openProcesses: (ProcessList) -> Void

    private let shownApps = 5

    var body: some View {
        let snapshot = monitor.appMemory
        let apps = snapshot.openApps
        let top = Array(apps.prefix(shownApps))
        let rest = apps.dropFirst(shownApps)
        let serverProcesses = Set(monitor.servers.flatMap { $0.processStarts.keys }).count
        VStack(spacing: 0) {
            summary(total: apps.reduce(0) { $0 + $1.memory }, count: apps.count)
            SectionDivider()
            VStack(spacing: 0) {
                ForEach(top) { app in
                    row(name: app.name, detail: L10n.format("%d processes", app.processCount), memory: app.memory) { icon(for: app) }
                }
                if !rest.isEmpty {
                    row(name: L10n.format(rest.count == 1 ? "%d other open app" : "%d other open apps", rest.count),
                        detail: L10n.format("%d processes", rest.reduce(0) { $0 + $1.processCount }),
                        memory: rest.reduce(0) { $0 + $1.memory }) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 12)).foregroundStyle(Theme.text2)
                    }
                }
                SectionDivider()
                processRow(.system, summary: snapshot.system, symbol: "gearshape")
                processRow(.background, summary: snapshot.background, symbol: "square.stack")
                row(name: L10n.text("Servers"), detail: L10n.format("%d processes", serverProcesses), memory: monitor.totalMemory) {
                    Image(systemName: "server.rack").font(.system(size: 11)).foregroundStyle(Theme.text2)
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func processRow(_ list: ProcessList, summary: ProcessMemory, symbol: String) -> some View {
        Button {
            openProcesses(list)
        } label: {
            row(name: list.title, detail: L10n.format("%d processes", summary.processCount), memory: summary.memory) {
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(Theme.text2)
            }
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Theme.text3)
                    .padding(.trailing, 5)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func summary(total: UInt64, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PageHeader(title: L10n.text("Apps"), back: back)
            HStack(alignment: .center) {
                let amount = Format.total(total)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(amount.number).font(Theme.display).foregroundStyle(Theme.text1)
                        .contentTransition(.numericText())
                    Text(amount.unit).font(Theme.mono).foregroundStyle(Theme.text3)
                }
                Spacer()
                Text(L10n.format(count == 1 ? "%d open app" : "%d open apps", count)).font(Theme.mono).foregroundStyle(Theme.text2)
            }
            Text(L10n.text("Open app memory includes helper processes and compressed memory."))
                .font(Theme.caption)
                .foregroundStyle(Theme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 12, leading: Theme.inset, bottom: 16, trailing: Theme.inset))
    }

    private func row<Icon: View>(name: String, detail: String, memory: UInt64, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 12) {
            icon().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.bodyMedium).foregroundStyle(Theme.text1).lineLimit(1).help(name)
                Text(detail).font(Theme.caption).foregroundStyle(Theme.text2).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Format.bytesString(memory)).font(Theme.mono).foregroundStyle(Theme.text1)
        }
        .padding(.horizontal, Theme.inset)
        .frame(height: 52)
    }

    @ViewBuilder private func icon(for app: AppMemory) -> some View {
        if let path = app.bundlePath {
            Image(nsImage: AppIcons.icon(for: path)).resizable().frame(width: 20, height: 20)
        } else if let agent = app.agent {
            AgentGlyph(kind: agent, size: 14, color: Theme.text1)
        } else {
            Image(systemName: "terminal").font(.system(size: 11)).foregroundStyle(Theme.text2)
        }
    }
}

struct ProcessListView: View {
    let list: ProcessList
    let summary: ProcessMemory
    let back: () -> Void

    private let rowHeight: CGFloat = 35
    private let columnHeaderHeight: CGFloat = 28
    private var maxListHeight: CGFloat { 10 * rowHeight + 17 }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                PageHeader(title: list.title, back: back)
                HStack {
                    Text(L10n.format(summary.processCount == 1 ? "%d process" : "%d processes", summary.processCount))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text2)
                    Spacer()
                    Text(Format.bytesString(summary.memory))
                        .font(Theme.monoMedium)
                        .foregroundStyle(Theme.text1)
                }
            }
            .padding(EdgeInsets(top: 12, leading: Theme.inset, bottom: 12, trailing: Theme.inset))
            SectionDivider()

            if summary.processes.isEmpty {
                Text(L10n.text("No processes"))
                    .font(Theme.body)
                    .foregroundStyle(Theme.text2)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(summary.processes) { process in
                                processRow(process)
                            }
                        } header: {
                            columnHeader
                        }
                    }
                }
                .frame(height: columnHeaderHeight + min(CGFloat(summary.processCount) * rowHeight, maxListHeight))
            }
        }
    }

    private var columnHeader: some View {
        HStack(spacing: 12) {
            Text(L10n.text("Process name"))
            Spacer(minLength: 0)
            Text("PID").frame(width: 48, alignment: .trailing)
            Text(L10n.text("Memory")).frame(width: 64, alignment: .trailing)
        }
        .font(Theme.caption)
        .foregroundStyle(Theme.text2)
        .padding(.horizontal, Theme.inset)
        .frame(height: columnHeaderHeight)
        .background(Theme.popoverBackground)
        .overlay(alignment: .bottom) { SectionDivider() }
    }

    private func processRow(_ process: MemoryProcess) -> some View {
        let memory = process.memory < UInt64(Format.megabyte)
            ? "\(process.memory / 1024) KB"
            : Format.bytesString(process.memory)
        return HStack(spacing: 12) {
            Text(process.name)
                .font(Theme.body)
                .foregroundStyle(Theme.text1)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(process.name)
            Spacer(minLength: 0)
            Text(String(process.pid))
                .font(Theme.mono)
                .foregroundStyle(Theme.text2)
                .frame(width: 48, alignment: .trailing)
                .accessibilityLabel(Text(verbatim: "PID \(process.pid)"))
            Text(memory)
                .font(Theme.mono)
                .foregroundStyle(Theme.text1)
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, Theme.inset)
        .frame(height: rowHeight)
        .overlay(alignment: .bottom) { SectionDivider().padding(.horizontal, Theme.inset) }
        .accessibilityElement(children: .combine)
    }
}
