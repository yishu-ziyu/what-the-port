import Foundation
import Testing
@testable import WhatThePort

struct KnownServicesTests {
    private func match(_ signature: String, brew: String? = nil, protected: Bool = false) -> KnownService? {
        KnownServices.match(signature: signature.lowercased(), brewService: brew, isProtected: protected)
    }

    @Test func hindsightDatabaseAndServiceAreToldApart() {
        let database = match("postgres /Users/me/.pg0/installation/18.1.0/bin/postgres -D /Users/me/.pg0/instances/hindsight-embed/data")
        let service = match("python3.13 /Users/me/.cache/uv/archive-v0/abc/bin/hindsight-api --port 9077")
        #expect(database?.name == L10n.text("Hindsight memory database"))
        #expect(service?.name == L10n.text("Hindsight memory service"))
    }

    @Test func connectorsAreNamedByBrand() {
        let notion = match("node /Users/me/.gemini/config/notion-mcp-daemon/node_modules/.bin/mcp-remote https://mcp.notion.com/mcp")
        #expect(notion?.name == L10n.format("%@ connector", "Notion"))
        #expect(match("node /Users/me/.gemini/config/lcu-mcp-daemon/server.mjs")?.name == L10n.format("%@ connector", "lcu"))
        // An unknown MCP daemon is still a background tool, shown under its project name.
        #expect(match("node /Users/me/tools/acme-mcp-daemon/index.js")?.name == "")
    }

    @Test func ordinaryDevServersAreNotKnown() {
        #expect(match("node /Users/me/Developer/open-connector/node_modules/.bin/vite --host 0.0.0.0") == nil)
        #expect(match("node --watch src/server/index.ts") == nil)
        // "ego" alone, as in "category", must not match the ego connector.
        #expect(match("node /Users/me/category-service/index.js") == nil)
    }

    @Test func homebrewAndProtectedServicesAreBackground() {
        #expect(match("redis-server *:6379", brew: "redis")?.name == "redis")
        #expect(match("postgres -D /usr/local/var/postgres", protected: true) != nil)
    }
}
