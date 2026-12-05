import Foundation
import Testing
@testable import WhatThePort

struct ScreenshotOCRTests {
    @Test func loadsConfigWithEnvironmentPrecedenceOverEnvFile() throws {
        let envFile = """
        # MiniMax credentials
        export MINIMAX_API_KEY="file-key"
        MINIMAX_ANTHROPIC_BASE_URL=https://api.minimaxi.com/anthropic
        MINIMAX_MODEL=MiniMax-M3
        """
        let fromFile = try ScreenshotOCRConfig.load(environment: [:], envFileText: envFile)
        #expect(fromFile.apiKey == "file-key")
        #expect(fromFile.baseURL.absoluteString == "https://api.minimaxi.com/anthropic")
        #expect(fromFile.model == "MiniMax-M3")
        #expect(fromFile.messagesURL.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")

        let overridden = try ScreenshotOCRConfig.load(
            environment: [
                "MINIMAX_API_KEY": "env-key",
                "MINIMAX_ANTHROPIC_BASE_URL": "https://example.com/anthropic/",
                "MINIMAX_MODEL": "MiniMax-M3-Custom",
            ],
            envFileText: envFile
        )
        #expect(overridden.apiKey == "env-key")
        #expect(overridden.messagesURL.absoluteString == "https://example.com/anthropic/v1/messages")
        #expect(overridden.model == "MiniMax-M3-Custom")
    }

    @Test func fallsBackToTokenPlanKeyAndRejectsMissingKeyOrInvalidURL() throws {
        let fallback = try ScreenshotOCRConfig.load(
            environment: [:],
            envFileText: "MINIMAX_TOKEN_PLAN_KEY=plan-key\n"
        )
        #expect(fallback.apiKey == "plan-key")
        #expect(fallback.model == ScreenshotOCRConfig.defaultModel)
        #expect(fallback.messagesURL.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")

        #expect(throws: ScreenshotOCRError.missingAPIKey) {
            try ScreenshotOCRConfig.load(environment: [:], envFileText: "")
        }
        #expect(throws: ScreenshotOCRError.invalidBaseURL) {
            try ScreenshotOCRConfig.load(
                environment: ["MINIMAX_API_KEY": "k", "MINIMAX_ANTHROPIC_BASE_URL": "not-a-url"],
                envFileText: ""
            )
        }
    }

    @Test func normalizesAnthropicMessagesEndpointPaths() throws {
        let plain = try ScreenshotOCRConfig.load(
            environment: ["MINIMAX_API_KEY": "k", "MINIMAX_ANTHROPIC_BASE_URL": "https://api.minimaxi.com/anthropic"],
            envFileText: ""
        )
        let withV1 = try ScreenshotOCRConfig.load(
            environment: ["MINIMAX_API_KEY": "k", "MINIMAX_ANTHROPIC_BASE_URL": "https://api.minimaxi.com/anthropic/v1/"],
            envFileText: ""
        )
        let full = try ScreenshotOCRConfig.load(
            environment: ["MINIMAX_API_KEY": "k", "MINIMAX_ANTHROPIC_BASE_URL": "https://api.minimaxi.com/anthropic/v1/messages"],
            envFileText: ""
        )
        #expect(plain.messagesURL.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")
        #expect(withV1.messagesURL.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")
        #expect(full.messagesURL.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")
    }

    @Test func buildsAnthropicVisionRequestWithBase64Image() throws {
        let config = ScreenshotOCRConfig(
            apiKey: "secret-key",
            baseURL: ScreenshotOCRConfig.defaultBaseURL,
            model: "MiniMax-M3"
        )
        let sampleImage = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let request = try ScreenshotOCRClient.makeRequest(imageData: sampleImage, mediaType: "image/png", config: config)

        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.minimaxi.com/anthropic/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret-key")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["model"] as? String == "MiniMax-M3")
        #expect((json["system"] as? String)?.contains("verbatim") == true)

        let messages = try #require(json["messages"] as? [[String: Any]])
        let content = try #require(messages.first?["content"] as? [[String: Any]])
        let imageBlock = try #require(content.first)
        let source = try #require(imageBlock["source"] as? [String: Any])
        #expect(imageBlock["type"] as? String == "image")
        #expect(source["type"] as? String == "base64")
        #expect(source["media_type"] as? String == "image/png")
        #expect(source["data"] as? String == sampleImage.base64EncodedString())
    }

    @Test func parsesVerbatimTextIgnoringThinkingBlocksAndPreservingLineBreaks() throws {
        let payload = """
        {
          "content": [
            { "type": "thinking", "thinking": "inspecting characters" },
            { "type": "text", "text": "第一行文字\\n第二行文字 123" }
          ]
        }
        """
        let extracted = try ScreenshotOCRClient.parseResponse(Data(payload.utf8))
        #expect(extracted == "第一行文字\n第二行文字 123")
    }

    @Test func stripsInlineThinkTagsAndRejectsEmptyOrMalformedResponses() throws {
        let wrapped = """
        {
          "content": [
            { "type": "text", "text": "<think>internal reasoning</think>\\nPortly OCR" }
          ]
        }
        """
        #expect(try ScreenshotOCRClient.parseResponse(Data(wrapped.utf8)) == "Portly OCR")

        let empty = """
        { "content": [ { "type": "text", "text": "   \\n  " } ] }
        """
        #expect(throws: ScreenshotOCRError.emptyText) {
            try ScreenshotOCRClient.parseResponse(Data(empty.utf8))
        }

        let sentinel = """
        { "content": [ { "type": "text", "text": "[[NO_TEXT]]" } ] }
        """
        #expect(throws: ScreenshotOCRError.emptyText) {
            try ScreenshotOCRClient.parseResponse(Data(sentinel.utf8))
        }

        #expect(throws: ScreenshotOCRError.invalidResponse) {
            try ScreenshotOCRClient.parseResponse(Data("not json".utf8))
        }
    }

    @Test func validatesHTTPStatusWithoutLeakingSecrets() {
        let response = HTTPURLResponse(
            url: ScreenshotOCRConfig.defaultBaseURL,
            statusCode: 401,
            httpVersion: nil,
            headerFields: nil
        )!
        do {
            try ScreenshotOCRClient.validate(response)
            Issue.record("Expected HTTP 401 to throw")
        } catch let error as ScreenshotOCRError {
            #expect(error == .httpStatus(401))
            let message = error.errorDescription ?? ""
            #expect(message.contains("401"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func formatsSingleLinePreviewAndKeepsSmallPNGsLossless() {
        #expect(ScreenshotOCRCoordinator.previewText(from: "  第一行\n\n第二行   第三列 ") == "第一行 第二行 第三列")
        let small = Data(repeating: 0xAB, count: 1024)
        let prepared = ScreenshotOCRClient.prepareImage(small)
        #expect(prepared.mediaType == "image/png")
        #expect(prepared.data == small)
    }
}
