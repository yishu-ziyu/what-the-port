import AppKit

/// Memory used by one app, with its helper processes folded in
/// (e.g. every "Google Chrome Helper" counts toward Google Chrome).
struct AppMemory: Identifiable, Equatable {
    let id: String
    let name: String
    let bundlePath: String?
    /// Set for coding agents, which have no app bundle of their own.
    let agent: AgentKind?
    let memory: UInt64
    /// The app's own process plus its helpers.
    let processCount: Int
}

struct MemoryProcess: Identifiable {
    let pid: pid_t
    let name: String
    let memory: UInt64

    var id: pid_t { pid }
}

struct ProcessMemory {
    private(set) var processes: [MemoryProcess] = []
    private(set) var memory: UInt64 = 0
    var processCount: Int { processes.count }

    mutating func add(_ process: MemoryProcess) {
        processes.append(process)
        memory += process.memory
    }

    mutating func sortByMemory() {
        processes.sort { lhs, rhs in
            if lhs.memory != rhs.memory { return lhs.memory > rhs.memory }
            return lhs.pid < rhs.pid
        }
    }
}

struct AppMemorySnapshot {
    var groups: [AppMemory] = []
    var openApps: [AppMemory] = []
    var system = ProcessMemory()
    var background = ProcessMemory()
}

struct OpenApplication {
    let pid: pid_t
    let name: String
    let bundlePath: String?

    var id: String { bundlePath ?? "open-app:\(pid)" }

    @MainActor
    static func running() -> [Self] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, app.activationPolicy == .regular else { return nil }
            let bundlePath = app.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path
            let name = app.localizedName ?? app.executableURL?.lastPathComponent ?? String(app.processIdentifier)
            return Self(pid: app.processIdentifier, name: name, bundlePath: bundlePath)
        }
    }
}

/// Adds up memory by app for everything that isn't a dev server. Only the
/// visible processes with a readable footprint contribute memory. Use from
/// one serial queue.
final class AppUsageScanner: @unchecked Sendable {
    private typealias Owner = (key: String, name: String, bundle: String?, agent: AgentKind?)

    /// Process and bundle lookups. Production uses libproc/AppKit; tests inject
    /// synthetic process trees and bundles so grouping rules run offline.
    struct Inspector {
        var allProcesses: () -> [pid_t: ProcSnapshot]
        var usage: (pid_t) -> ProcUsage?
        var executablePath: (pid_t) -> String?
        var responsiblePid: (pid_t) -> pid_t?
        var appBundle: (String) -> String?
        var bundleInfo: (String) -> [String: Any]?

        init(
            allProcesses: @escaping () -> [pid_t: ProcSnapshot] = ProcessInspector.allProcesses,
            usage: @escaping (pid_t) -> ProcUsage? = ProcessInspector.usage,
            executablePath: @escaping (pid_t) -> String? = ProcessInspector.executablePath,
            responsiblePid: ((pid_t) -> pid_t?)? = nil,
            appBundle: ((String) -> String?)? = nil,
            bundleInfo: @escaping (String) -> [String: Any]? = { Bundle(path: $0)?.infoDictionary }
        ) {
            self.allProcesses = allProcesses
            self.usage = usage
            self.executablePath = executablePath
            self.responsiblePid = responsiblePid ?? AppUsageScanner.responsiblePid
            self.appBundle = appBundle ?? AppUsageScanner.appBundle(containing:)
            self.bundleInfo = bundleInfo
        }
    }

    private let inspector: Inspector
    /// Reading Info.plist hits disk, so bundle display names are cached across scans.
    /// Process ownership is resolved fresh each scan because responsibility and
    /// parent links change when a session exits or its children are reparented.
    private var bundleNames: [String: String] = [:]

    init(inspector: Inspector = Inspector()) {
        self.inspector = inspector
    }

    func scan(excluding excluded: Set<pid_t>, openApps: [OpenApplication]) -> AppMemorySnapshot {
        let processes = inspector.allProcesses()
        let openByPid = Dictionary(openApps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let openByID = Dictionary(openApps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var paths: [pid_t: String?] = [:]
        func path(_ pid: pid_t) -> String? {
            if let cached = paths[pid] { return cached }
            let value = inspector.executablePath(pid)
            paths[pid] = value
            return value
        }

        var totals: [String: (name: String, bundle: String?, agent: AgentKind?, memory: UInt64, processes: Int)] = [:]
        var snapshot = AppMemorySnapshot()
        for process in processes.values where !excluded.contains(process.pid) {
            guard let usage = inspector.usage(process.pid), usage.footprint > 0 else { continue }
            let owner: Owner
            let isSystem: Bool
            let processName: String
            if let app = openByPid[process.pid] {
                owner = (app.id, app.name, app.bundlePath, nil)
                isSystem = false
                processName = app.name
            } else {
                owner = self.owner(of: process, processes: processes, path: path)
                let executable = path(process.pid)
                isSystem = Self.isSystem(owner: owner, executable: executable)
                processName = executable?.split(separator: "/").last.map(String.init) ?? process.comm
            }
            totals[owner.key, default: (owner.name, owner.bundle, owner.agent, 0, 0)].memory += usage.footprint
            totals[owner.key]?.processes += 1
            if openByID[owner.key] == nil {
                let member = MemoryProcess(pid: process.pid, name: processName, memory: usage.footprint)
                if isSystem {
                    snapshot.system.add(member)
                } else {
                    snapshot.background.add(member)
                }
            }
        }
        snapshot.system.sortByMemory()
        snapshot.background.sortByMemory()
        snapshot.groups = totals
            .map { AppMemory(id: $0.key, name: $0.value.name, bundlePath: $0.value.bundle, agent: $0.value.agent,
                             memory: $0.value.memory, processCount: $0.value.processes) }
            .sorted { $0.memory > $1.memory }
        snapshot.openApps = openByID.values.map { app in
            let measured = totals[app.id]
            return AppMemory(id: app.id, name: app.name, bundlePath: app.bundlePath, agent: nil,
                             memory: measured?.memory ?? 0, processCount: measured?.processes ?? 0)
        }.sorted {
            if $0.memory != $1.memory { return $0.memory > $1.memory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return snapshot
    }

    private static let systemDirectories = ["/System/", "/usr/libexec/", "/usr/lib/", "/usr/bin/", "/usr/sbin/", "/bin/", "/sbin/"]

    private static func isSystem(owner: Owner, executable: String?) -> Bool {
        if let bundle = owner.bundle { return bundle.hasPrefix("/System/") }
        guard owner.agent == nil, let path = executable else { return false }
        return systemDirectories.contains { path.hasPrefix($0) }
    }

    /// Who a process's memory belongs to: a coding agent, the agent or app
    /// responsible for it, the nearest agent or app that launched it, or failing
    /// that its process name.
    private func owner(of process: ProcSnapshot, processes: [pid_t: ProcSnapshot],
                       path: (pid_t) -> String?) -> Owner {
        if let own = path(process.pid),
           let agent = Self.agent(forExecutable: own, comm: process.comm, appBundle: inspector.appBundle) {
            return ("agent:" + agent.rawValue, agent.rawValue, nil, agent)
        }
        // XPC helpers (WebKit content, app services) are children of launchd;
        // macOS records the app they work for as their "responsible" process.
        if let responsible = inspector.responsiblePid(process.pid), responsible != process.pid,
           let executable = path(responsible) {
            // A CLI agent can live inside a helper bundle of its own (Claude Code's
            // inner claude.app is also named "Claude Code"). Its responsible children
            // belong to the agent group, not to a second group named after that bundle.
            let responsibleComm = processes[responsible]?.comm ?? (executable as NSString).lastPathComponent
            if let agent = Self.agent(forExecutable: executable, comm: responsibleComm,
                                      appBundle: inspector.appBundle) {
                return ("agent:" + agent.rawValue, agent.rawValue, nil, agent)
            }
            if let bundle = inspector.appBundle(executable) {
                return (bundle, displayName(forBundle: bundle), bundle, nil)
            }
        }
        var current: ProcSnapshot? = process
        var hops = 0
        while let candidate = current, hops < 12 {
            if let executable = path(candidate.pid) {
                if let agent = Self.agent(forExecutable: executable, comm: candidate.comm, appBundle: inspector.appBundle) {
                    return ("agent:" + agent.rawValue, agent.rawValue, nil, agent)
                }
                if let bundle = inspector.appBundle(executable) {
                    return (bundle, displayName(forBundle: bundle), bundle, nil)
                }
            }
            guard candidate.ppid > 1 else { break }
            current = processes[candidate.ppid]
            hops += 1
        }
        return ("process:" + process.comm, process.comm, nil, nil)
    }

    /// `responsibility_get_pid_responsible_for_pid` is what Activity Monitor
    /// uses to group helpers under their app. It isn't in the public headers.
    private static let responsibleFunction: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    private static func responsiblePid(_ pid: pid_t) -> pid_t? {
        guard let function = responsibleFunction else { return nil }
        let result = function(pid)
        return result > 0 ? result : nil
    }

    /// The outermost real app bundle in a path, so nested helper apps roll up to
    /// their parent. Folders that merely end in ".app" (like Application
    /// Support/com.conductor.app) aren't bundles, so require an Info.plist.
    private static func appBundle(containing path: String) -> String? {
        var searchStart = path.startIndex
        while let range = path.range(of: ".app/", range: searchStart..<path.endIndex) {
            let candidate = String(path[..<range.lowerBound]) + ".app"
            if FileManager.default.fileExists(atPath: candidate + "/Contents/Info.plist") { return candidate }
            searchStart = range.upperBound
        }
        return nil
    }

    private static func agent(forExecutable path: String, comm: String,
                              appBundle: (String) -> String?) -> AgentKind? {
        let lowered = path.lowercased()
        // Desktop apps like Claude.app are apps, not the CLI agents.
        if appBundle(path) != nil, !lowered.contains("claude-code") { return nil }
        if comm == "claude" || lowered.contains("@anthropic-ai/claude-code") || lowered.hasSuffix("/claude") { return .claudeCode }
        if comm == "codex" || lowered.contains("/codex/") || lowered.hasSuffix("/codex") { return .codex }
        return nil
    }

    private func displayName(forBundle path: String) -> String {
        if let cached = bundleNames[path] { return cached }
        let info = inspector.bundleInfo(path)
        let name = info?["CFBundleDisplayName"] as? String
            ?? info?["CFBundleName"] as? String
            ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        bundleNames[path] = name
        return name
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache[path] = icon
        return icon
    }
}
