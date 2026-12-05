import AppKit
import Foundation
import ImageIO

/// Loads personal MiniMax credentials from environment variables or `~/.config/ai-providers/env.local`.
struct ScreenshotOCRConfig: Equatable, Sendable {
    let apiKey: String
    let baseURL: URL
    let model: String

    static let defaultBaseURL = URL(string: "https://api.minimaxi.com/anthropic")!
    static let defaultModel = "MiniMax-M3"
    static let defaultEnvFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/ai-providers/env.local")

    var messagesURL: URL {
        let trimmed = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.hasSuffix("/v1/messages") {
            return URL(string: trimmed) ?? baseURL
        }
        if trimmed.hasSuffix("/v1") {
            return URL(string: "\(trimmed)/messages") ?? baseURL.appendingPathComponent("messages")
        }
        return URL(string: "\(trimmed)/v1/messages") ?? baseURL.appendingPathComponent("v1/messages")
    }

    static func load(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        envFileText: String? = nil
    ) throws -> ScreenshotOCRConfig {
        let rawEnv = envFileText ?? ((try? String(contentsOf: defaultEnvFile, encoding: .utf8)) ?? "")
        let fileValues = CaptionModels.parseEnvironment(rawEnv)

        func value(_ key: String) -> String {
            let fromEnv = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !fromEnv.isEmpty { return fromEnv }
            return fileValues[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        let apiKey = !value("MINIMAX_API_KEY").isEmpty ? value("MINIMAX_API_KEY") : value("MINIMAX_TOKEN_PLAN_KEY")
        guard !apiKey.isEmpty else { throw ScreenshotOCRError.missingAPIKey }

        let baseRaw = value("MINIMAX_ANTHROPIC_BASE_URL")
        let baseURL: URL
        if baseRaw.isEmpty {
            baseURL = defaultBaseURL
        } else {
            guard let parsed = URL(string: baseRaw),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  parsed.host != nil else {
                throw ScreenshotOCRError.invalidBaseURL
            }
            baseURL = parsed
        }

        let model = value("MINIMAX_MODEL").isEmpty ? defaultModel : value("MINIMAX_MODEL")
        return ScreenshotOCRConfig(apiKey: apiKey, baseURL: baseURL, model: model)
    }
}

enum ScreenshotOCRError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidBaseURL
    case httpStatus(Int)
    case emptyText
    case invalidResponse
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return L10n.text("Configure MINIMAX_API_KEY in ~/.config/ai-providers/env.local.")
        case .invalidBaseURL:
            return L10n.text("MiniMax base URL is invalid.")
        case .httpStatus(let code):
            return L10n.format("MiniMax request failed (HTTP %d).", code)
        case .emptyText:
            return L10n.text("No text found in selection.")
        case .invalidResponse:
            return L10n.text("MiniMax returned an unexpected response.")
        case .captureFailed(let detail):
            return detail.isEmpty ? L10n.text("Couldn’t start screenshot") : detail
        }
    }
}

enum ScreenshotOCRClient {
    static let noTextSentinel = "[[NO_TEXT]]"

    static let systemPrompt = """
    Extract all visible text from the image verbatim.
    Preserve original line breaks and reading order.
    Output only the extracted text without translation, summary, markdown fences, or explanation.
    If the image contains no readable text, output exactly \(noTextSentinel) and nothing else.
    """

    static let maxLosslessBytes = 1_500_000
    static let maxImageDimension: CGFloat = 2400

    /// Keep smaller screenshots as lossless PNG for sharp text; shrink oversized captures to JPEG.
    static func prepareImage(_ pngData: Data) -> (data: Data, mediaType: String) {
        guard pngData.count > maxLosslessBytes,
              let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return (pngData, "image/png")
        }

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let longest = max(width, height)
        let targetImage: CGImage
        if longest > maxImageDimension {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxImageDimension),
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            targetImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? cgImage
        } else {
            targetImage = cgImage
        }

        let rep = NSBitmapImageRep(cgImage: targetImage)
        if let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]), jpeg.count < pngData.count {
            return (jpeg, "image/jpeg")
        }
        return (pngData, "image/png")
    }

    static func makeRequest(imageData: Data, mediaType: String = "image/png", config: ScreenshotOCRConfig) throws -> URLRequest {
        var request = URLRequest(url: config.messagesURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(config.apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "model": config.model,
            "max_tokens": 2048,
            "temperature": 0.1,
            "system": systemPrompt,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": mediaType,
                                "data": imageData.base64EncodedString(),
                            ],
                        ],
                        [
                            "type": "text",
                            "text": "Extract all visible text from this image verbatim. If there is no text, reply \(noTextSentinel).",
                        ],
                    ],
                ]
            ],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ScreenshotOCRError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            // Provider error bodies can echo request payloads. Never expose them or credentials.
            throw ScreenshotOCRError.httpStatus(http.statusCode)
        }
    }

    static func parseResponse(_ data: Data) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = object["content"] as? [[String: Any]] else {
            throw ScreenshotOCRError.invalidResponse
        }
        let texts = blocks.compactMap { block -> String? in
            guard block["type"] as? String == "text", let text = block["text"] as? String else { return nil }
            let cleaned = stripLeadingThinkBlock(text).trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        }
        let joined = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty, joined != noTextSentinel else { throw ScreenshotOCRError.emptyText }
        return joined
    }

    static func stripLeadingThinkBlock(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("<think>"), let end = trimmed.range(of: "</think>") {
            trimmed = String(trimmed[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    static func recognize(
        imageData: Data,
        config: ScreenshotOCRConfig,
        session: URLSession = .shared
    ) async throws -> String {
        let prepared = prepareImage(imageData)
        let request = try makeRequest(imageData: prepared.data, mediaType: prepared.mediaType, config: config)
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        try validate(response)
        return try parseResponse(data)
    }
}

/// Runs interactive area selection, sends the capture to MiniMax-M3, and copies extracted text.
@MainActor
final class ScreenshotOCRCoordinator {
    static let shared = ScreenshotOCRCoordinator()

    private(set) var isBusy = false
    private var captureProcess: Process?
    private var recognitionTask: Task<Void, Never>?
    private var activeTempDirectory: URL?

    func startCaptureAndRecognize() {
        guard !isBusy else { return }

        let config: ScreenshotOCRConfig
        do {
            config = try ScreenshotOCRConfig.load()
        } catch {
            OCRStatusHUD.shared.show(.failed(message: error.localizedDescription))
            return
        }

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("portly-ocr-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(
                at: tempDirectory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            OCRStatusHUD.shared.show(.failed(message: ScreenshotOCRError.captureFailed(error.localizedDescription).localizedDescription))
            return
        }

        let imageURL = tempDirectory.appendingPathComponent("selection.png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-d", "-i", "-s", imageURL.path]

        isBusy = true
        activeTempDirectory = tempDirectory
        captureProcess = process

        process.terminationHandler = { _ in
            let imageData = try? Data(contentsOf: imageURL)
            try? FileManager.default.removeItem(at: tempDirectory)
            DispatchQueue.main.async {
                ScreenshotOCRCoordinator.shared.handleCaptureFinished(
                    tempDirectory: tempDirectory,
                    imageData: imageData,
                    config: config
                )
            }
        }

        do {
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: tempDirectory)
            resetState()
            OCRStatusHUD.shared.show(.failed(message: ScreenshotOCRError.captureFailed(error.localizedDescription).localizedDescription))
        }
    }

    func cancel() {
        recognitionTask?.cancel()
        recognitionTask = nil
        if let captureProcess, captureProcess.isRunning {
            captureProcess.terminate()
        }
        captureProcess = nil
        if let activeTempDirectory {
            try? FileManager.default.removeItem(at: activeTempDirectory)
            self.activeTempDirectory = nil
        }
        isBusy = false
        OCRStatusHUD.shared.hide()
    }

    private func handleCaptureFinished(tempDirectory: URL, imageData: Data?, config: ScreenshotOCRConfig) {
        guard activeTempDirectory == tempDirectory else { return }
        captureProcess = nil
        activeTempDirectory = nil

        guard let imageData, !imageData.isEmpty else {
            // Cancelled with Esc or empty selection: leave the clipboard untouched.
            isBusy = false
            return
        }

        OCRStatusHUD.shared.show(.loading)
        recognitionTask = Task {
            do {
                let text = try await ScreenshotOCRClient.recognize(imageData: imageData, config: config)
                guard !Task.isCancelled else { return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
                OCRStatusHUD.shared.show(.copied(preview: Self.previewText(from: text)))
            } catch is CancellationError {
                OCRStatusHUD.shared.hide()
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? L10n.text("Couldn’t recognize text.")
                OCRStatusHUD.shared.show(.failed(message: message))
            }
            self.recognitionTask = nil
            self.isBusy = false
        }
    }

    private func resetState() {
        captureProcess = nil
        activeTempDirectory = nil
        recognitionTask = nil
        isBusy = false
    }

    nonisolated static func previewText(from text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
