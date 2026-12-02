import Foundation

/// Which section of the servers list a server belongs to.
enum ServerGroup: CaseIterable {
    /// Clean up suggests stopping it (idle, worktree deleted, running too long).
    case cleanable
    /// A project server you are working with.
    case inUse
    /// Databases, AI memory and connectors that other tools rely on.
    case background
}

/// A background service recognised by its command line, with a plain name
/// and what stops working when it's turned off.
struct KnownService: Equatable {
    let name: String
    let consequence: String
}

enum KnownServices {
    /// Everything we match against, lowercased: executable, arguments and
    /// working directory. Built from data the scan already collected.
    static func signature(of server: Server) -> String {
        var parts = [server.processName, server.command ?? "", server.cwd ?? ""]
        if let launch = server.launch {
            parts.append(launch.executablePath)
            parts.append(contentsOf: launch.arguments)
        }
        return parts.joined(separator: " ").lowercased()
    }

    /// MCP connectors that run as local daemons, by the names their folders
    /// or packages carry.
    private static let connectors: [([String], String)] = [
        (["notion-mcp", "mcp.notion.com"], "Notion"),
        (["lcu-mcp"], "lcu"),
        (["ego-mcp"], "ego"),
        (["figma-mcp", "mcp.figma.com"], "Figma"),
        (["github-mcp", "api.githubcopilot.com/mcp"], "GitHub"),
    ]

    static func match(_ server: Server) -> KnownService? {
        match(signature: signature(of: server), brewService: server.brewService, isProtected: server.isProtected)
    }

    static func match(signature s: String, brewService: String?, isProtected: Bool) -> KnownService? {
        if s.contains("hindsight") {
            if s.contains(".pg0") || s.contains("postgres") {
                return KnownService(name: L10n.text("Hindsight memory database"), consequence: L10n.text("Off: AI forgets project history"))
            }
            return KnownService(name: L10n.text("Hindsight memory service"), consequence: L10n.text("Off: AI forgets project history"))
        }
        for (keys, brand) in connectors where keys.contains(where: s.contains) {
            return KnownService(name: L10n.format("%@ connector", brand), consequence: L10n.format("Off: %@ tools stop working for AI", brand))
        }
        if s.contains("mcp-daemon") || s.contains("mcp-server") || s.contains("mcp-remote") {
            return KnownService(name: "", consequence: L10n.text("Off: its AI tools stop working"))
        }
        if let brewService {
            return KnownService(name: brewService, consequence: L10n.text("Off: apps that use it stop working"))
        }
        if isProtected {
            return KnownService(name: "", consequence: L10n.text("Off: apps that use it stop working"))
        }
        return nil
    }
}
