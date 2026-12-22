import Foundation
import Testing
@testable import WhatThePort

struct AppUsageTests {
    private let claudeApp = "/Applications/Claude.app"
    private let innerClaudeCodeApp = "/Users/test/Library/Application Support/Claude/claude-code-fixed/a/claude.app"
    private let chatGPTApp = "/Applications/ChatGPT.app"

    /// Mirrors the live layout that produced two different "Claude Code" groups:
    /// the CLI binary sits inside an inner `claude.app` whose CFBundleName is also
    /// "Claude Code", while `disclaimer` and desktop helpers belong to Claude.app.
    private func makeClaudeWorld() -> (AppUsageScanner.Inspector, OpenApplications) {
        var processes: [pid_t: ProcSnapshot] = [:]
        var paths: [pid_t: String] = [:]
        var responsible: [pid_t: pid_t] = [:]
        var footprints: [pid_t: UInt64] = [:]
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        func add(_ pid: pid_t, ppid: pid_t, comm: String, path: String, resp: pid_t, mb: UInt64) {
            processes[pid] = ProcSnapshot(pid: pid, ppid: ppid, comm: comm,
                                          startTime: base.addingTimeInterval(TimeInterval(pid)))
            paths[pid] = path
            responsible[pid] = resp
            footprints[pid] = mb * 1_048_576
        }

        let cli = innerClaudeCodeApp + "/Contents/MacOS/claude"
        let disclaimer = claudeApp + "/Contents/Helpers/disclaimer"
        let cuaNode = chatGPTApp + "/Contents/Resources/cua_node/bin/node"

        add(100, ppid: 1, comm: "Claude", path: claudeApp + "/Contents/MacOS/Claude", resp: 100, mb: 300)
        add(101, ppid: 100, comm: "Claude Helper", path: claudeApp + "/Contents/Frameworks/Claude Helper.app/Contents/MacOS/Claude Helper", resp: 100, mb: 600)
        add(110, ppid: 100, comm: "disclaimer", path: disclaimer, resp: 100, mb: 1)
        add(111, ppid: 110, comm: "claude", path: cli, resp: 111, mb: 220)
        add(112, ppid: 111, comm: "node", path: "/opt/homebrew/bin/node", resp: 111, mb: 40)
        add(113, ppid: 112, comm: "node", path: cuaNode, resp: 111, mb: 30)
        add(114, ppid: 111, comm: "aoci", path: "/Users/test/.local/bin/aoci", resp: 111, mb: 20)
        add(115, ppid: 111, comm: "zsh", path: "/bin/zsh", resp: 111, mb: 3)
        add(116, ppid: 115, comm: "Python", path: "/opt/homebrew/bin/python3", resp: 111, mb: 16)
        add(120, ppid: 100, comm: "disclaimer", path: disclaimer, resp: 100, mb: 1)
        add(121, ppid: 120, comm: "claude", path: cli, resp: 121, mb: 150)
        add(122, ppid: 121, comm: "node", path: "/opt/homebrew/bin/node", resp: 121, mb: 50)

        // Unrelated apps and standalone processes that must not be pulled into Claude Code.
        add(200, ppid: 1, comm: "ChatGPT", path: chatGPTApp + "/Contents/MacOS/ChatGPT", resp: 200, mb: 300)
        add(201, ppid: 200, comm: "ChatGPT Helper", path: chatGPTApp + "/Contents/Frameworks/ChatGPT Helper.app/Contents/MacOS/ChatGPT Helper", resp: 200, mb: 120)
        add(202, ppid: 1, comm: "node", path: "/opt/homebrew/bin/node", resp: 202, mb: 70)

        let bundles = [
            (path: chatGPTApp, name: "ChatGPT"),
            (path: claudeApp, name: "Claude"),
            (path: innerClaudeCodeApp, name: "Claude Code"),
        ].sorted { $0.path.count < $1.path.count }

        let inspector = AppUsageScanner.Inspector(
            allProcesses: { processes },
            usage: { pid in footprints[pid].map { ProcUsage(footprint: $0, cpuNanoseconds: 0) } },
            executablePath: { paths[$0] },
            responsiblePid: { responsible[$0] },
            appBundle: { path in bundles.first(where: { path.hasPrefix($0.path + "/") })?.path },
            bundleInfo: { path in
                bundles.first(where: { $0.path == path }).map { ["CFBundleName": $0.name] }
            }
        )
        let open = [
            OpenApplication(pid: 100, name: "Claude", bundlePath: claudeApp),
            OpenApplication(pid: 200, name: "ChatGPT", bundlePath: chatGPTApp),
        ]
        return (inspector, open)
    }

    typealias OpenApplications = [OpenApplication]

    @Test func claudeCodeCLIsAndTheirResponsibleChildrenShareOneGroup() throws {
        let (inspector, open) = makeClaudeWorld()
        let scanner = AppUsageScanner(inspector: inspector)

        for pass in ["cold", "cached"] {
            let snapshot = scanner.scan(excluding: [], openApps: open)
            let namedClaudeCode = snapshot.groups.filter { $0.name == AgentKind.claudeCode.rawValue }
            #expect(namedClaudeCode.count == 1, "\(pass) scan must not split Claude Code into same-name groups")

            let agentGroup = try #require(snapshot.groups.first { $0.agent == .claudeCode })
            #expect(agentGroup.agent == .claudeCode)
            #expect(agentGroup.bundlePath == nil)
            #expect(agentGroup.processCount == 8)
            #expect(agentGroup.memory == (220 + 40 + 30 + 20 + 3 + 16 + 150 + 50) * 1_048_576)
            #expect(!snapshot.groups.contains { $0.id == innerClaudeCodeApp || $0.bundlePath == innerClaudeCodeApp })

            let claudeDesktop = try #require(snapshot.groups.first { $0.id == claudeApp })
            #expect(claudeDesktop.name == "Claude")
            #expect(claudeDesktop.processCount == 4)
            #expect(claudeDesktop.memory == (300 + 600 + 1 + 1) * 1_048_576)

            let chatGPT = try #require(snapshot.groups.first { $0.id == chatGPTApp })
            #expect(chatGPT.processCount == 2)
            #expect(chatGPT.memory == (300 + 120) * 1_048_576)
        }
    }

    @Test func excludedDevServerProcessesLeaveAgentGroupOnlyOnce() throws {
        let (inspector, open) = makeClaudeWorld()
        let scanner = AppUsageScanner(inspector: inspector)
        let snapshot = scanner.scan(excluding: [113, 116], openApps: open)

        let agentGroup = try #require(snapshot.groups.first { $0.agent == .claudeCode })
        #expect(agentGroup.processCount == 6)
        #expect(agentGroup.memory == (220 + 40 + 20 + 3 + 150 + 50) * 1_048_576)
        #expect(snapshot.groups.filter { $0.name == "Claude Code" }.count == 1)
        #expect(snapshot.groups.reduce(0) { $0 + $1.processCount } == 15 - 2)
    }

    @Test func repeatedScansMatchFreshScanAfterSpawnsExitsAndPIDReuse() throws {
        let open = [
            OpenApplication(pid: 100, name: "Claude", bundlePath: claudeApp),
            OpenApplication(pid: 200, name: "ChatGPT", bundlePath: chatGPTApp),
        ]
        final class Box: @unchecked Sendable {
            var processes: [pid_t: ProcSnapshot] = [:]
            var paths: [pid_t: String] = [:]
            var responsible: [pid_t: pid_t] = [:]
            var footprints: [pid_t: UInt64] = [:]
        }
        let box = Box()
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        func put(_ pid: pid_t, _ ppid: pid_t, _ comm: String, _ path: String, _ resp: pid_t, _ mb: UInt64) {
            box.processes[pid] = ProcSnapshot(pid: pid, ppid: ppid, comm: comm, startTime: base.addingTimeInterval(TimeInterval(pid)))
            box.paths[pid] = path
            box.responsible[pid] = resp
            box.footprints[pid] = mb * 1_048_576
        }
        let cli = innerClaudeCodeApp + "/Contents/MacOS/claude"
        put(100, 1, "Claude", claudeApp + "/Contents/MacOS/Claude", 100, 300)
        put(110, 100, "disclaimer", claudeApp + "/Contents/Helpers/disclaimer", 100, 1)
        put(111, 110, "claude", cli, 111, 220)
        put(112, 111, "node", "/opt/homebrew/bin/node", 111, 40)
        put(121, 100, "claude", cli, 121, 150)

        let bundles: [(path: String, name: String)] = [(claudeApp, "Claude"), (innerClaudeCodeApp, "Claude Code")]
        let inspector = AppUsageScanner.Inspector(
            allProcesses: { box.processes },
            usage: { pid in box.footprints[pid].map { ProcUsage(footprint: $0, cpuNanoseconds: 0) } },
            executablePath: { box.paths[$0] },
            responsiblePid: { box.responsible[$0] },
            appBundle: { path in bundles.first(where: { path.hasPrefix($0.path + "/") })?.path },
            bundleInfo: { path in bundles.first(where: { $0.path == path }).map { ["CFBundleName": $0.name] } }
        )
        let reusedScanner = AppUsageScanner(inspector: inspector)
        var excluded: Set<pid_t> = []

        for step in 0..<6 {
            if step > 0 {
                // Process exit, spawn, and PID reuse with a new startTime.
                box.processes.removeValue(forKey: 112)
                box.footprints.removeValue(forKey: 112)
                put(130 + Int32(step), 121, "node", "/opt/homebrew/bin/node", 121, UInt64(30 + step))
                // Reuse PID 121 (previously a claude CLI) as a standalone node daemon with new startTime.
                if step == 3 {
                    put(121, 1, "node", "/opt/homebrew/bin/node", 121, 80)
                    box.processes[121] = ProcSnapshot(pid: 121, ppid: 1, comm: "node",
                                                      startTime: Date(timeIntervalSince1970: 1_800_000_000 + Double(step)))
                    box.responsible[121] = 121
                }
                excluded = step % 2 == 0 ? [131] : []
            }
            let cached = reusedScanner.scan(excluding: excluded, openApps: open)
            let fresh = AppUsageScanner(inspector: inspector).scan(excluding: excluded, openApps: open)
            let expectedProcessCount = box.processes.values.filter { !excluded.contains($0.pid) && (box.footprints[$0.pid] ?? 0) > 0 }.count
            #expect(cached.groups.sorted { $0.id < $1.id } == fresh.groups.sorted { $0.id < $1.id },
                    "step \(step) reused scanner diverged from fresh scan: cached=\(cached.groups) fresh=\(fresh.groups)")
            #expect(cached.groups.reduce(0) { $0 + $1.processCount } == expectedProcessCount)
            #expect(cached.groups.map(\.id).count == Set(cached.groups.map(\.id)).count)
        }
    }
}
