//
//  DemoLocalBackend.swift
//  AssistantDemoShared
//
//  In-process `AssistantLLMBackend` + `AssistantLocalInferenceQueue` example
//  demonstrating pluggable local inference, live streaming image generation,
//  citation linking, and Prompt Cache token usage reporting without any
//  third-party ML dependency.
//

import AssistantKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public final class DemoCustomLocalBackend: AssistantLLMBackend, @unchecked Sendable {
    public let id = "demo.inprocess.local"
    public let displayName = "Demo Custom Backend (In-Process)"

    private let queue = AssistantLocalInferenceQueue()

    public init() {}

    public func capabilities(for _: String) -> AssistantModelCapabilities {
        [.visual, .auditory, .tools, .reasoning]
    }

    public func streamCompletion(
        request: AssistantLLMBackendRequest,
        onEvent: @escaping @Sendable (AssistantLLMBackendEvent) async -> Void
    ) async throws {
        try await queue.run {
            let hasToolResult = request.messages.contains {
                if case .toolResult = $0 { return true }
                return false
            }

            if !hasToolResult, request.tools.contains(where: { $0.name == "demo_inspect_env" }) {
                await onEvent(.reasoningDelta("Inspecting local environment via custom backend tool bridge…"))
                try await Task.sleep(for: .milliseconds(160))
                await onEvent(.toolCall(LLMToolCall(
                    id: "demo_backend_call_\(UUID().uuidString.prefix(8))",
                    name: "demo_inspect_env",
                    argumentsJSON: #"{"reason":"Gather runtime details and reference links"}"#
                )))
                return
            }

            await onEvent(.reasoningDelta("Running serialized local inference on AssistantLocalInferenceQueue…"))
            try await Task.sleep(for: .milliseconds(160))

            let chunks = [
                "### In-Process `AssistantLLMBackend` Demo\n\n",
                "- Routed via **`AssistantLocalInferenceQueue`** (zero external ML dependencies).\n",
                "- Tool reference linked automatically via `AssistantCitationResolver`: [^1].\n",
                "- Live generated PNG preview streamed below alongside Prompt Cache token usage.\n",
            ]
            for chunk in chunks {
                try Task.checkCancellation()
                await onEvent(.textDelta(chunk))
                try await Task.sleep(for: .milliseconds(60))
            }

            if let png = Self.makeGeneratedBadgePNG() {
                await onEvent(.imageGenerated(LLMImageAttachment(data: png, mimeType: "image/png")))
            }

            await onEvent(.usage(LLMTokenUsage(promptTokens: 640, completionTokens: 128, cachedTokens: 480)))
        }
    }

    public func offloadResources() async {
        await queue.requestOffload()
    }

    private static func makeGeneratedBadgePNG() -> Data? {
        let width = 360
        let height = 200
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let colors: [CGColor] = [
            CGColor(red: 0.22, green: 0.25, blue: 0.72, alpha: 1),
            CGColor(red: 0.14, green: 0.62, blue: 0.56, alpha: 1),
            CGColor(red: 0.90, green: 0.48, blue: 0.18, alpha: 1),
        ]
        for (idx, color) in colors.enumerated() {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: idx * (width / colors.count), y: 0, width: (width / colors.count) + 2, height: height))
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
        ctx.fillEllipse(in: CGRect(x: 130, y: 50, width: 100, height: 100))

        guard let cgImage = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
