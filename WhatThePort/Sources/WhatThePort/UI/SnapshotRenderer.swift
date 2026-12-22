import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications

/// `WhatThePort --snapshot <dir>` scans for a few seconds, renders each popover
/// page with live data to PNG, and exits. Useful for checking the UI without
/// clicking the menu bar.
@MainActor
enum SnapshotRenderer {
    /// Uses the production query/store/view. Test-reader override is confined to this explicit capture command.
    static func runAIUsage(directory: String) {
        configureAppearance()
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let provider = CommandLine.arguments.firstIndex(of: "--ai-usage-provider")
            .flatMap { CommandLine.arguments.dropFirst($0 + 1).first }.flatMap(AIUsageProvider.init(rawValue:)) ?? .codex
        var client = ProviderUsageClient.system(provider: provider)
        if let index = CommandLine.arguments.firstIndex(of: "--ai-usage-test-reader"),
           let path = CommandLine.arguments.dropFirst(index + 1).first {
            client = ProviderUsageClient(helper: URL(fileURLWithPath: path), owner: "explicit-capture-fixture", provider: provider)
        }
        let store = AIUsageStore(client: client, cacheURL: output.appendingPathComponent("query-cache.json"))
        var completed = false
        Task { await store.refresh(); completed = true }
        let deadline = Date().addingTimeInterval(35)
        while !completed && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard completed else { fputs("Usage capture timed out\n", stderr); exit(1) }
        if let snapshot = store.snapshot, let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: output.appendingPathComponent("reading.json"), options: .atomic)
        }
        let suite = "wtp-ai-capture-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for mode in ["overview", "pace", "rings"] {
            defaults.set(mode == "overview" ? "pace" : mode, forKey: "aiUsage.displayMode")
            let view = AIUsageView(store: store, startsInDetail: mode != "overview", defaults: defaults, refreshOnAppear: false)
                .frame(width: Theme.popoverWidth)
                .background(Theme.popoverBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(20)
                .background(Theme.snapshotBackground)
            let size = NSHostingView(rootView: view).fittingSize
            renderWindow(view, size: size, to: output.appendingPathComponent("\(mode).png"))
        }
        print("Codex state: \(store.state); returned windows: \(store.snapshot?.windows.count ?? 0)")
        exit(store.state == .ready ? 0 : 1)
    }

    static func runAIProviders(directory: String) {
        configureAppearance()
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let catalog = AIUsageCatalog()
        var completed = false
        Task { await catalog.refreshAll(); await TokenUsageModel.shared.load(); completed = true }
        let deadline = Date().addingTimeInterval(110)
        while !completed && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        guard completed else { fputs("Provider capture timed out\n", stderr); exit(1) }
        let dashboard = AIUsageDashboard(catalog: catalog, refreshOnAppear: false)
            .frame(width: Theme.popoverWidth).background(Theme.popoverBackground)
        renderWindow(dashboard, size: NSSize(width: Theme.popoverWidth, height: 540), to: output.appendingPathComponent("overview.png"))
        // The full scroll content, for reviewing everything below the fold.
        let full = AIUsageDashboard(catalog: catalog, refreshOnAppear: false, fullHeight: true)
            .frame(width: Theme.popoverWidth).background(Theme.popoverBackground)
        renderWindow(full, size: NSHostingView(rootView: full).fittingSize, to: output.appendingPathComponent("overview-full.png"))
        let suite = "wtp-ai-capture-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var results: [[String: Any]] = []
        for store in catalog.stores {
            for mode in ["pace", "rings"] {
                defaults.set(mode, forKey: "aiUsage.displayMode")
                let view = AIUsageView(store: store, startsInDetail: true, defaults: defaults, refreshOnAppear: false)
                    .frame(width: Theme.popoverWidth).background(Theme.popoverBackground)
                renderWindow(view, size: NSHostingView(rootView: view).fittingSize,
                             to: output.appendingPathComponent("\(store.provider.rawValue)-\(mode).png"))
            }
            results.append(["provider": store.provider.rawValue, "state": String(describing: store.state),
                            "windows": store.snapshot?.windows.count ?? 0, "estimated": store.snapshot?.isEstimated ?? false,
                            "issue": store.issue.map { String(describing: $0) } ?? "none"])
        }
        if let data = try? JSONSerialization.data(withJSONObject: results, options: [.sortedKeys, .prettyPrinted]) {
            try? data.write(to: output.appendingPathComponent("results.json"), options: .atomic)
        }
        print("Provider capture finished: \(catalog.stores.filter { $0.state == .ready }.count)/\(catalog.stores.count) queries returned data")
        exit(0)
    }

    static func run(monitor: ServerMonitor, directory: String) {
        configureAppearance()
        let scheme: ColorScheme = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
        for _ in 0..<5 {
            monitor.scanNow()
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        monitor.scanNow()

        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        var pages: [(String, PopoverRoute, Bool)] = [("servers", .servers, false), ("cleanup", .servers, true), ("apps", .apps, false)]
        if let first = monitor.servers.first(where: { $0.agent != nil }) ?? monitor.servers.first {
            pages.insert(("detail", .detail(port: first.port), false), at: 1)
        }
        if let multi = monitor.servers.first(where: { !$0.extraPorts.isEmpty }) {
            pages.insert(("detail-multiport", .detail(port: multi.port), false), at: 1)
        }
        for (name, route, cleaning) in pages {
            // Render the same page at the popover's width without its menu-bar
            // window fitter, which would resize away the snapshot padding.
            let view = snapshotPage(monitor: monitor, route: route, cleaning: cleaning)
                .frame(width: Theme.popoverWidth)
                .background(Theme.popoverBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(20)
                .background(Theme.snapshotBackground)
                .environment(\.colorScheme, scheme)
            let size = NSHostingView(rootView: view).fittingSize
            renderWindow(view, size: size, to: output.appendingPathComponent("\(name).png"))
        }

        for pane in SettingsPane.allCases {
            renderWindow(SettingsView(monitor: monitor, initialPane: pane), size: CGSize(width: 740, height: 560),
                         to: output.appendingPathComponent("settings-\(pane.id.lowercased().replacingOccurrences(of: " & ", with: "-").replacingOccurrences(of: " ", with: "-")).png"))
        }

        // UI examples only: these captions do not come from live recognition.
        let captionExample = CaptionSegment(
            original: "Today we compare Claude Sonnet and GPT 6.1 on four real-world tests.",
            translated: "我们用四项真实场景测试，比较 Claude Sonnet 和 GPT 6.1。")
        renderWindow(LiveCaptionsView(captions: LiveCaptions(snapshotSegments: [captionExample])),
                     size: CGSize(width: 640, height: 173), to: output.appendingPathComponent("captions.png"), styleMask: [.borderless], fitHeight: true)
        renderWindow(LiveCaptionsView(captions: LiveCaptions(snapshotSegments: [captionExample]), previewTransparent: true, previewControls: true),
                     size: CGSize(width: 640, height: 173), to: output.appendingPathComponent("captions-transparent.png"), styleMask: [.borderless], fitHeight: true)
        renderWindow(LiveCaptionsView(captions: LiveCaptions()), size: CGSize(width: 420, height: 210),
                     to: output.appendingPathComponent("captions-empty.png"), styleMask: [.borderless], fitHeight: true)

        for step in OnboardingStep.allCases {
            renderWindow(OnboardingView(monitor: monitor, step: step), size: CGSize(width: 480, height: 620),
                         to: output.appendingPathComponent("onboarding-\(step.rawValue + 1).png"))
        }

        // App icon master: 824pt artwork centred on a 1024pt canvas, per the macOS icon grid.
        let iconRenderer = ImageRenderer(content: AppIconView(size: 824).frame(width: 1024, height: 1024))
        iconRenderer.scale = 1
        if let cgImage = iconRenderer.cgImage,
           let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) {
            try? png.write(to: output.appendingPathComponent("appicon-1024.png"))
        }

        let icon = MenuBarIcon.image(glyph: monitor.needsAttention ? .alert : .colon, count: monitor.servers.count)
        if let tiff = icon.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: output.appendingPathComponent("menubar-icon.png"))
        }

        for server in monitor.servers {
            print("\(server.portsLabel)  \(server.project.name)  branch=\(server.project.branch ?? "-")  root=\(server.command ?? "-")  procs=\(server.processes.count)  mem=\(Format.bytesString(server.memory))  cpu=\(Format.percent(server.cpu))  agent=\(server.agent.map { "\($0.kind.rawValue): \($0.title ?? "?")" } ?? "-")  ws=\(server.conductorWorkspace ?? "-")")
        }
        print("apps: " + monitor.otherApps.prefix(8).map { "\($0.name) \(Format.bytesString($0.memory))" }.joined(separator: ", "))
        exit(0)
    }

    @ViewBuilder private static func snapshotPage(monitor: ServerMonitor, route: PopoverRoute, cleaning: Bool) -> some View {
        switch route {
        case .servers:
            ServersView(monitor: monitor, startCleaning: cleaning, openServer: { _ in }, openApps: {}, openSettings: {})
        case .detail(let port):
            if let server = monitor.server(port: port) {
                ServerDetailView(server: server, monitor: monitor, back: {})
            }
        case .apps:
            AppsView(monitor: monitor, back: {}, openProcesses: { _ in })
        case .processes(let list):
            ProcessListView(list: list, summary: list.summary(in: monitor.appMemory), back: {})
        }
    }

    /// Deterministic onboarding samples. These services never request real
    /// notification permission, alter login items, or change preferences.
    static func runOnboarding(monitor: ServerMonitor, directory: String) {
        configureAppearance()
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let samples: [(String, OnboardingStep, UNAuthorizationStatus, SMAppService.Status)] = [
            ("tools-loading", .tools, .authorized, .enabled),
            ("tools-confirmed", .tools, .authorized, .enabled),
            ("tools-missing", .tools, .authorized, .enabled),
            ("setup-actions", .leaks, .notDetermined, .notRegistered),
            ("setup-pending", .leaks, .notDetermined, .notRegistered),
            ("setup-confirmed", .leaks, .authorized, .enabled),
            ("setup-approval", .leaks, .denied, .requiresApproval),
        ]
        for (name, step, authorization, login) in samples {
            let services = OnboardingServices(
                detect: { tool in
                    if name == "tools-loading", tool != .claude { try? await Task.sleep(for: .seconds(5)) }
                    return name != "tools-missing" || tool != .github
                },
                notifications: { authorization },
                requestNotifications: { try await Task.sleep(for: .seconds(5)) },
                login: { login },
                registerLogin: { try await Task.sleep(for: .seconds(5)) }
            )
            let status = OnboardingStatus(services: services)
            if name == "setup-pending" {
                Task {
                    await status.refreshSetup()
                    async let notification: Void = status.allowNotifications()
                    async let registration: Void = status.addLoginItem()
                    _ = await (notification, registration)
                }
            }
            renderWindow(OnboardingView(monitor: monitor, status: status, step: step),
                         size: CGSize(width: 480, height: 620),
                         to: output.appendingPathComponent("\(name).png"))
        }
        // What people updating from before usage sharing see.
        renderWindow(OnboardingView(monitor: monitor, step: .usage, usageOnly: true), size: CGSize(width: 480, height: 620),
                     to: output.appendingPathComponent("usage-after-update.png"))
        exit(0)
    }

    private static func configureAppearance() {
        // Override only this snapshot process; never change the Mac's appearance.
        if let index = CommandLine.arguments.firstIndex(of: "--appearance"),
           let value = CommandLine.arguments.dropFirst(index + 1).first {
            guard value == "light" || value == "dark" else {
                fputs("--appearance must be light or dark\n", stderr)
                exit(1)
            }
            NSApp.appearance = NSAppearance(named: value == "dark" ? .darkAqua : .aqua)
        }
    }

    /// AppKit-backed controls (toggles, pickers, forms) don't draw in
    /// ImageRenderer, so render them in a real off-screen window instead.
    static func renderWindow<V: View>(_ view: V, size: CGSize, to url: URL,
                                      styleMask: NSWindow.StyleMask = [.titled, .fullSizeContentView], fitHeight: Bool = false) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: styleMask, backing: .buffered, defer: false)
        window.appearance = NSApp.effectiveAppearance
        if !styleMask.contains(.titled) {
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
        }
        window.contentView = host
        window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        host.layoutSubtreeIfNeeded()
        if fitHeight {
            var frame = window.frame
            frame.size.height = host.fittingSize.height
            window.setFrame(frame, display: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        defer { window.orderOut(nil) }
        // Capturing your own window doesn't need Screen Recording permission.
        // CGWindowListCreateImage is hidden from the Swift SDK, so look it up.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let createImage = unsafeBitCast(symbol, to: CreateImage.self)
        let includingWindow: UInt32 = 1 << 3, boundsIgnoreFraming: UInt32 = 1 << 0, bestResolution: UInt32 = 1 << 3
        guard let image = createImage(.null, includingWindow, UInt32(window.windowNumber), boundsIgnoreFraming | bestResolution)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
