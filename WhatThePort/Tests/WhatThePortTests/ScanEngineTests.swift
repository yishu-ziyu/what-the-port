import Foundation
import Testing
@testable import WhatThePort

struct ScanEngineTests {
    private final class Fixture {
        var processes: [pid_t: ProcSnapshot] = [:]
        var sockets = SocketScan()
        var usages: [pid_t: ProcUsage] = [:]
        var arguments: [pid_t: ProcArgs] = [:]
        var reads: [pid_t: Int] = [:]
        let epoch = Date(timeIntervalSince1970: 1_700_000_000)
        var config = ScanConfig(minPort: 3000, maxPort: 9999, allowlist: ["node", "Python", "python3"],
                                linkClaude: false, linkCodex: false, linkConductor: false, showBranches: false)
        lazy var engine = ScanEngine(inspector: .init(
            usage: { [unowned self] pid in
                reads[pid, default: 0] += 1
                return usages[pid]
            },
            arguments: { [unowned self] in arguments[$0] },
            currentDirectory: { _ in NSTemporaryDirectory() }
        ))

        func process(_ pid: pid_t, parent: pid_t = 1, name: String = "node", memory: UInt64 = 100) {
            processes[pid] = ProcSnapshot(pid: pid, ppid: parent, comm: name, startTime: epoch)
            usages[pid] = ProcUsage(footprint: memory, cpuNanoseconds: 0)
            arguments[pid] = ProcArgs(executablePath: "/usr/local/bin/\(name)", arguments: [name, "server.js"], environment: [:])
        }

        func listen(_ pid: pid_t, port: Int) {
            sockets.listenerPidsByPort[port, default: []].insert(pid)
            if !sockets.listening.contains(where: { $0.port == port }) {
                sockets.listening.append(ListeningSocket(port: port, pid: pid, command: processes[pid]!.comm, addresses: ["127.0.0.1"]))
            }
        }

        func scan(after seconds: Double = 0) -> [Server] {
            engine.scan(config, sockets: sockets, processes: processes, now: epoch.addingTimeInterval(seconds))
        }
    }

    @Test func siblingsHaveSeparateResourcesAndStopTargets() {
        let fixture = Fixture()
        fixture.process(10, memory: 1000) // shared orchestrator must not be charged to either row
        fixture.process(20, parent: 10, memory: 200)
        fixture.process(21, parent: 20, name: "esbuild", memory: 30)
        fixture.process(30, parent: 10, memory: 500)
        fixture.listen(20, port: 3000)
        fixture.listen(20, port: 3001)
        fixture.listen(30, port: 8000)
        let rows = fixture.scan()
        #expect(rows.map(\.port) == [3000, 8000])
        #expect(rows.map(\.ports) == [[3000, 3001], [8000]])
        #expect(rows.map(\.memory) == [230, 500])
        #expect(rows.map(\.rootPid) == [20, 30])
        #expect(Set(rows[0].processStarts.keys) == [20, 21])
        #expect(Set(rows[1].processStarts.keys) == [30])
        #expect(fixture.reads == [20: 1, 21: 1, 30: 1])
        let resources = ServerResources(rows)
        #expect(resources.memory == 730)
        #expect(resources.memoryByPort == [3000: 230, 8000: 500])
        #expect(ServerResources(Array(rows.prefix(1))).memory == 230)
    }

    @Test func cpuIsSampledOnceAndMergedAcrossPorts() {
        let fixture = Fixture()
        fixture.process(20)
        fixture.listen(20, port: 3000)
        fixture.listen(20, port: 3001)
        _ = fixture.scan()
        fixture.usages[20] = ProcUsage(footprint: 100, cpuNanoseconds: 500_000_000)
        let rows = fixture.scan(after: 1)
        #expect(rows.count == 1)
        #expect(rows[0].ports == [3000, 3001])
        #expect(rows[0].cpu == 50)
        #expect(rows[0].history.last!.cpu == 50)
        #expect(ServerResources(rows).cpu == 50)
        #expect(fixture.reads[20] == 2)
    }

    @Test func multiPortProcessMergesInSortedOrderAndKeepsHistory() {
        let fixture = Fixture()
        fixture.config.maxPort = 20000
        fixture.process(20, memory: 95 * 1_048_576)
        // Deliberately register the higher port first (as lsof/libproc fd order can).
        fixture.listen(20, port: 17692)
        fixture.listen(20, port: 7678)
        fixture.sockets.inboundConnections[7678] = 2
        fixture.sockets.inboundConnections[17692] = 1
        let first = fixture.scan()
        #expect(first.count == 1)
        #expect(first[0].port == 7678)
        #expect(first[0].ports == [7678, 17692])
        #expect(first[0].extraPorts == [17692])
        #expect(first[0].connections == 3)
        #expect(first[0].history.count == 1)

        // Closing the secondary port keeps the same process history continuous.
        fixture.sockets.listening.removeAll { $0.port == 17692 }
        fixture.sockets.listenerPidsByPort[17692] = nil
        let second = fixture.scan(after: 2)
        #expect(second.count == 1)
        #expect(second[0].port == 7678)
        #expect(second[0].ports == [7678])
        #expect(second[0].history.count == 2)
    }

    @Test func growthInOneServerDoesNotFlagItsSiblings() {
        let fixture = Fixture()
        fixture.process(10)
        fixture.process(20, parent: 10)
        fixture.process(30, parent: 10)
        fixture.listen(20, port: 3000)
        fixture.listen(30, port: 8000)
        _ = fixture.scan()
        fixture.usages[30] = ProcUsage(footprint: 100 + 600 * 1_048_576, cpuNanoseconds: 0)
        _ = fixture.scan(after: 91)
        let rows = fixture.scan(after: 121)
        #expect(rows[0].memoryGrowth == 0)
        #expect(!rows[0].isLeaking())
        #expect(rows[1].memoryGrowth == 600 * 1_048_576)
        #expect(rows[1].isLeaking())
    }

    @Test func buildStepSpikesDontReadAsGrowth() {
        let mib: UInt64 = 1_048_576
        let fixture = Fixture()
        fixture.process(10, memory: 800 * mib)
        fixture.listen(10, port: 3000)
        for second in stride(from: 0.0, through: 120, by: 5) { _ = fixture.scan(after: second) }

        // A compiler child takes 600 MiB for 14 seconds, then exits.
        fixture.process(11, parent: 10, name: "clang", memory: 600 * mib)
        for second in stride(from: 125.0, through: 135, by: 5) {
            let row = fixture.scan(after: second)[0]
            #expect(row.memory == 1400 * mib, "The whole tree is still counted")
            #expect(!row.isLeaking())
        }
        fixture.processes[11] = nil
        #expect(fixture.scan(after: 140)[0].memoryGrowth == 0)

        // Growth that holds for 30 seconds still counts.
        fixture.process(11, parent: 10, name: "clang", memory: 600 * mib)
        for second in stride(from: 145.0, through: 170, by: 5) { #expect(!fixture.scan(after: second)[0].isLeaking()) }
        let held = fixture.scan(after: 175)[0]
        #expect(held.memoryGrowth == Int64(600 * mib))
        #expect(held.isLeaking())
        #expect(held.status(alertThreshold: 2 * 1024 * mib) == .attention)
    }

    @Test func hiddenListenersStillLimitOwnership() {
        let fixture = Fixture()
        fixture.process(10)
        fixture.process(20, parent: 10)
        fixture.process(30, parent: 10, name: "not-allowed")
        fixture.listen(20, port: 3000)
        fixture.listen(30, port: 12000) // outside both the port range and allowlist
        let rows = fixture.scan()
        #expect(rows.count == 1)
        #expect(rows[0].rootPid == 20)
        #expect(Set(rows[0].processStarts.keys) == [20])
    }

    @Test func packageManagerAndWorkersStayWithAnExclusiveServer() {
        let fixture = Fixture()
        fixture.process(5, name: "zsh")
        fixture.process(10, parent: 5, name: "npm")
        fixture.process(15, parent: 10, name: "sh")
        fixture.process(20, parent: 15)
        fixture.process(21, parent: 20, name: "esbuild")
        fixture.listen(20, port: 3000)
        let row = fixture.scan()[0]
        #expect(row.rootPid == 10)
        #expect(Set(row.processStarts.keys) == [10, 15, 20, 21])
        #expect(row.launch?.executablePath == "/usr/local/bin/npm")
    }

    @Test func restartKeepsExclusiveShellBelowSharedRunner() {
        let fixture = Fixture()
        fixture.process(10, name: "npm")
        fixture.process(15, parent: 10, name: "sh")
        fixture.arguments[15] = ProcArgs(executablePath: "/bin/sh", arguments: ["sh", "-c", "next dev"], environment: [:])
        fixture.process(20, parent: 15)
        fixture.arguments[20] = ProcArgs(executablePath: "/usr/local/bin/node", arguments: ["next-server (v16.0.0)"], environment: [:])
        fixture.process(30, parent: 10)
        fixture.listen(20, port: 3000)
        fixture.listen(30, port: 8000)
        let row = fixture.scan()[0]
        #expect(row.rootPid == 15)
        #expect(Set(row.processStarts.keys) == [15, 20])
        #expect(row.launch?.arguments == ["sh", "-c", "next dev"])
    }

    @Test func restartNeverChoosesAnUnrelatedHelper() {
        let fixture = Fixture()
        fixture.process(10, name: "npm")
        fixture.arguments[10] = ProcArgs(executablePath: "/usr/local/bin/npm", arguments: ["npm run dev"], environment: [:])
        fixture.process(11, parent: 10, name: "esbuild") // traversed before the listener
        fixture.process(20, parent: 10)
        fixture.listen(20, port: 3000)
        #expect(fixture.scan()[0].launch?.executablePath == "/usr/local/bin/node")
    }

    @Test func sharedSocketReloadersKeepTheirWorkers() {
        let fixture = Fixture()
        fixture.process(10, name: "Python")
        fixture.process(20, parent: 10, name: "Python")
        fixture.process(30, parent: 10, name: "Python")
        fixture.listen(20, port: 8000) // lsof may report a worker before its parent
        fixture.listen(10, port: 8000)
        fixture.listen(30, port: 8000)
        let rows = fixture.scan()
        #expect(rows.count == 1)
        #expect(rows[0].rootPid == 10)
        #expect(Set(rows[0].processStarts.keys) == [10, 20, 30])
    }

    @Test func nestedIndependentServiceIsExcluded() {
        let fixture = Fixture()
        fixture.process(10)
        fixture.process(20, parent: 10, name: "sh")
        fixture.process(30, parent: 20)
        fixture.process(40, parent: 10, name: "esbuild")
        fixture.listen(10, port: 3000)
        fixture.listen(30, port: 8000)
        let rows = fixture.scan()
        #expect(Set(rows[0].processStarts.keys) == [10, 40])
        #expect(Set(rows[1].processStarts.keys) == [20, 30])
    }

    @Test func previewDoesNotOwnItsParentService() {
        let fixture = Fixture()
        fixture.process(10)
        fixture.process(20, parent: 10)
        fixture.process(30, parent: 20, name: "Python")
        fixture.listen(10, port: 7678)
        fixture.listen(30, port: 8793)
        let rows = fixture.scan()
        #expect(rows.map(\.rootPid) == [10, 20])
        #expect(Set(rows[0].processStarts.keys) == [10])
        #expect(Set(rows[1].processStarts.keys) == [20, 30])
    }

    @Test func reusedPIDStartsFreshCPUAndHistory() {
        let fixture = Fixture()
        fixture.process(20)
        fixture.listen(20, port: 3000)
        _ = fixture.scan()
        fixture.usages[20] = ProcUsage(footprint: 200, cpuNanoseconds: 1_000_000_000)
        fixture.processes[20] = ProcSnapshot(pid: 20, ppid: 1, comm: "node", startTime: fixture.epoch.addingTimeInterval(1))
        let row = fixture.scan(after: 2)[0]
        #expect(row.cpu == 0)
        #expect(row.history.count == 1)
        #expect(row.memoryGrowth == 0)
    }

    @Test func frameworkPythonIsDetectedButEmbeddedBackendsStayHidden() {
        let fixture = Fixture()
        fixture.process(20, name: "Python")
        fixture.listen(20, port: 8765)
        fixture.process(30, name: "Python")
        fixture.listen(30, port: 8766)
        fixture.arguments[20] = ProcArgs(executablePath: "/opt/homebrew/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python", arguments: ["python3", "-m", "http.server"], environment: [:])
        fixture.arguments[30] = ProcArgs(executablePath: "/Applications/Editor.app/Contents/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python", arguments: ["python3", "backend.py"], environment: [:])
        #expect(fixture.scan().map(\.port) == [8765])
        #expect(ScanEngine.isInsideApp("/Applications/Editor.app/Contents/MacOS/node"))
        #expect(ScanEngine.isInsideApp("/Applications/Python.app/Contents/MacOS/Python"))
        #expect(!ScanEngine.isInsideApp("/Library/Frameworks/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"))
        #expect(!ScanEngine.isInsideApp("/project/.venv/bin/python3.12"))
    }

    @Test func versionedPythonNamesRespectUserAllowlist() {
        #expect(ScanEngine.isAllowed("python3.14", in: ["python3"]))
        #expect(ScanEngine.isAllowed("Python", in: ["Python"]))
        #expect(!ScanEngine.isAllowed("python3.14", in: ["node"]))
        #expect(!ScanEngine.isAllowed("python3.helper", in: ["python3"]))
        #expect(!ScanEngine.isAllowed("python3.", in: ["python3"]))
    }
}
