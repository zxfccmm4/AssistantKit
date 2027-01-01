//
//  FlowDown6FeatureTests.swift
//  AssistantKitTests
//
//  Regression tests for FlowDown 6.0-inspired capabilities:
//  - Stop reason parsing & legacy Codable compatibility
//  - Prompt-cache 70% trim anchor memoization & reset reason priority
//  - Endpoint origin binding, credential redaction, and secret scrubbing
//  - Streaming crash-recovery checkpoints & duplicate avoidance
//  - Optional reasoning full-text search
//  - Tool-generated file attachments (sidecar persistence, orphan GC, prompt exclusion)
//  - Non-destructive downstream branch tree & `.assistantconv` archive merge
//

import Foundation
import XCTest
@testable import AssistantKit
@testable import AssistantUI

final class FlowDown6FeatureTests: XCTestCase {
    // MARK: - Stop Reason Parsing & Codable Compatibility

    func testStopReasonWireMappingAndMessageBackwardCompatibility() throws {
        XCTAssertEqual(LLMStopReason(wireValue: "length"), .lengthLimit)
        XCTAssertEqual(LLMStopReason(wireValue: "max_tokens"), .lengthLimit)
        XCTAssertEqual(LLMStopReason(wireValue: "max_output_tokens"), .lengthLimit)
        XCTAssertEqual(LLMStopReason(wireValue: "incomplete"), .lengthLimit)
        XCTAssertEqual(LLMStopReason(wireValue: "stop"), .endTurn)
        XCTAssertEqual(LLMStopReason(wireValue: "end_turn"), .endTurn)
        XCTAssertEqual(LLMStopReason(wireValue: "tool_calls"), .toolUse)
        XCTAssertEqual(LLMStopReason(wireValue: "tool_use"), .toolUse)
        XCTAssertEqual(LLMStopReason(wireValue: "content_filter"), .contentFilter)
        XCTAssertNil(LLMStopReason(wireValue: nil))
        XCTAssertNil(LLMStopReason(wireValue: "  "))

        let msg = AssistantChatMessage(
            role: .assistant,
            text: "Truncated output",
            stopReason: .lengthLimit,
            cacheResetReason: .modelChanged
        )
        let encoded = try JSONEncoder().encode(msg)
        let decoded = try JSONDecoder().decode(AssistantChatMessage.self, from: encoded)
        XCTAssertEqual(decoded.stopReason, .lengthLimit)
        XCTAssertEqual(decoded.cacheResetReason, .modelChanged)

        // Legacy JSON missing stopReason / cacheResetReason must decode cleanly.
        let legacyJSON = """
        {"id":"\(UUID().uuidString)","role":"assistant","text":"Legacy reply"}
        """.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(AssistantChatMessage.self, from: legacyJSON)
        XCTAssertNil(legacy.stopReason)
        XCTAssertNil(legacy.cacheResetReason)
    }

    // MARK: - RemoteLLMClient SSE Stop Reason Parsing

    func testRemoteLLMClientParsesStopReasonsAcrossAllThreeProtocols() async throws {
        final class SSEStubURLProtocol: URLProtocol, @unchecked Sendable {
            static let lock = NSLock()
            nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

            override func startLoading() {
                Self.lock.lock()
                let fn = Self.handler
                Self.lock.unlock()
                let (status, body) = fn?(request) ?? (200, "")
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: status,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/event-stream"]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }

            override func stopLoading() {}
        }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [SSEStubURLProtocol.self]
        let stubSession = URLSession(configuration: sessionConfig)
        let client = RemoteLLMClient(session: stubSession)

        // 1) OpenAI Chat Completions finish_reason == "length"
        SSEStubURLProtocol.handler = { _ in
            (200, """
            data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":null}]}

            data: {"choices":[{"delta":{},"finish_reason":"length"}]}

            data: [DONE]

            """)
        }
        let openAIConfig = AIProviderConfig(name: "TestOAI", kind: .openAI, baseURL: "https://example.invalid/v1", model: "gpt-4o")
        let oaiTurn = try await client.streamCompletion(
            config: openAIConfig,
            apiKey: "sk-test",
            systemPrompt: "",
            messages: [.user(text: "hi")],
            tools: [],
            onTextDelta: { _ in }
        )
        XCTAssertEqual(oaiTurn.text, "Hi")
        XCTAssertEqual(oaiTurn.stopReason, .lengthLimit)

        // 2) OpenAI Responses API response.incomplete
        SSEStubURLProtocol.handler = { _ in
            (200, """
            data: {"type":"response.output_text.delta","item_id":"item_1","delta":"Partial"}

            data: {"type":"response.incomplete","response":{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"}}}

            """)
        }
        var respConfig = openAIConfig
        respConfig.wireFormatOverride = .openAIResponses
        let respTurn = try await client.streamCompletion(
            config: respConfig,
            apiKey: "sk-test",
            systemPrompt: "",
            messages: [.user(text: "hi")],
            tools: [],
            onTextDelta: { _ in }
        )
        XCTAssertEqual(respTurn.text, "Partial")
        XCTAssertEqual(respTurn.stopReason, .lengthLimit)

        // 3) Anthropic Messages stop_reason == "max_tokens"
        SSEStubURLProtocol.handler = { _ in
            (200, """
            data: {"type":"message_start","message":{"usage":{"input_tokens":10}}}

            data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Cut"}}

            data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"},"usage":{"output_tokens":5}}

            """)
        }
        let anthropicConfig = AIProviderConfig(name: "TestClaude", kind: .anthropic, baseURL: "https://example.invalid", model: "claude-sonnet-4-20250514")
        let antTurn = try await client.streamCompletion(
            config: anthropicConfig,
            apiKey: "sk-ant-test",
            systemPrompt: "",
            messages: [.user(text: "hi")],
            tools: [],
            onTextDelta: { _ in }
        )
        XCTAssertEqual(antTurn.text, "Cut")
        XCTAssertEqual(antTurn.stopReason, .lengthLimit)
    }

    // MARK: - Prompt Cache 70% Trim Anchor Reuse & Fingerprint Priority

    func testPromptTrimAnchorReusesCutPointAndDetectsPrefixChanges() {
        var messages: [AssistantChatMessage] = []
        for idx in 0 ..< 16 {
            messages.append(AssistantChatMessage(role: .user, text: "User turn \(idx): " + String(repeating: "a", count: 900)))
            messages.append(AssistantChatMessage(role: .assistant, text: "Reply \(idx): " + String(repeating: "b", count: 900)))
        }
        messages.append(AssistantChatMessage(role: .user, text: "Latest question"))

        let first = ConversationContextBuilder.build(
            messages: messages,
            baseSystemPrompt: "System",
            tools: [],
            tokenBudget: 4_000,
            modelKey: "p1:gpt-4o"
        )
        XCTAssertTrue(first.didPrune)
        XCTAssertFalse(first.didReuseTrimAnchor)
        XCTAssertEqual(first.updatedTrimAnchors.count, 1)
        XCTAssertNotNil(first.trimAnchorHash)

        // Appending a small follow-up turn reuses the exact memoized cut point.
        var extended = messages
        extended.append(AssistantChatMessage(role: .assistant, text: "Short answer"))
        extended.append(AssistantChatMessage(role: .user, text: "Another short question"))
        let second = ConversationContextBuilder.build(
            messages: extended,
            baseSystemPrompt: "System",
            tools: [],
            tokenBudget: 4_000,
            modelKey: "p1:gpt-4o",
            existingTrimAnchors: first.updatedTrimAnchors
        )
        XCTAssertTrue(second.didReuseTrimAnchor)
        XCTAssertEqual(second.trimAnchorHash, first.trimAnchorHash)

        // Mutating an evicted earlier message invalidates anchor reuse.
        var mutated = extended
        mutated[0].text = "Edited earlier turn"
        let third = ConversationContextBuilder.build(
            messages: mutated,
            baseSystemPrompt: "System",
            tools: [],
            tokenBudget: 4_000,
            modelKey: "p1:gpt-4o",
            existingTrimAnchors: second.updatedTrimAnchors
        )
        XCTAssertFalse(third.didReuseTrimAnchor)

        // Fingerprint reset priority order.
        let base = AssistantPromptCacheFingerprint(
            model: "p1:m1",
            systemPromptHash: 1,
            toolsHash: 2,
            trimAnchorHash: nil,
            historyPrefixHash: 3,
            settingsHash: 4
        )
        XCTAssertNil(base.resetReason(comparedTo: base))
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m2", systemPromptHash: 9, toolsHash: 9, trimAnchorHash: 9, historyPrefixHash: 9, settingsHash: 9)
                .resetReason(comparedTo: base),
            .modelChanged
        )
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m1", systemPromptHash: 9, toolsHash: 9, trimAnchorHash: 9, historyPrefixHash: 9, settingsHash: 9)
                .resetReason(comparedTo: base),
            .systemPromptChanged
        )
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m1", systemPromptHash: 1, toolsHash: 9, trimAnchorHash: 9, historyPrefixHash: 9, settingsHash: 9)
                .resetReason(comparedTo: base),
            .toolsChanged
        )
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m1", systemPromptHash: 1, toolsHash: 2, trimAnchorHash: 9, historyPrefixHash: 9, settingsHash: 9)
                .resetReason(comparedTo: base),
            .contextTrimmed
        )
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m1", systemPromptHash: 1, toolsHash: 2, trimAnchorHash: nil, historyPrefixHash: 9, settingsHash: 9)
                .resetReason(comparedTo: base),
            .earlierMessagesChanged
        )
        XCTAssertEqual(
            AssistantPromptCacheFingerprint(model: "p1:m1", systemPromptHash: 1, toolsHash: 2, trimAnchorHash: nil, historyPrefixHash: 3, settingsHash: 9)
                .resetReason(comparedTo: base),
            .requestSettingsChanged
        )
    }

    // MARK: - Endpoint Security, Config Exchange Redaction & Origin Binding

    @MainActor
    func testEndpointRedactionAndOriginBinding() async throws {
        XCTAssertEqual(AssistantEndpointSecurity.normalizedOrigin(from: "https://API.Example.COM:443/v1/chat"), "https://api.example.com")
        XCTAssertEqual(AssistantEndpointSecurity.normalizedOrigin(from: "http://localhost:8080/v1"), "http://localhost:8080")
        XCTAssertEqual(
            AssistantEndpointSecurity.redactURL("https://user:pass@api.example.com/v1?api_key=secret123&mode=fast"),
            "https://api.example.com/v1?api_key=REDACTED&mode=fast"
        )

        let rawProvider = AIProviderConfig(
            name: "Custom",
            kind: .openAICompatible,
            baseURL: "https://alice:hunter2@api.example.com/v1?token=abc",
            customHeaders: ["Authorization": "Bearer secret", "X-Team": "core"],
            additionalBodyFields: [
                "api_key": .string("sk-body-leak"),
                "reasoning_effort": .string("high"),
                "nested": .object(["client_secret": .string("s3cr3t"), "keep": .bool(true)]),
            ],
            boundEndpointOrigin: "https://api.example.com"
        )
        let rawMCP = AssistantMCPServerConfig(
            name: "Docs",
            endpointURL: "https://mcp.example.com/sse?access_token=xyz",
            headers: ["X-API-Key": "k", "Accept": "text/event-stream"]
        )
        let bundle = AssistantConfigExchangeBundle(
            includesSecrets: true,
            providers: [rawProvider],
            providerAPIKeys: [rawProvider.id: "sk-keychain"],
            mcpServers: [rawMCP]
        )
        let redacted = bundle.redacted()
        XCTAssertTrue(redacted.providerAPIKeys.isEmpty)
        XCTAssertNil(redacted.providers[0].boundEndpointOrigin)
        XCTAssertFalse(redacted.providers[0].baseURL.contains("hunter2"))
        XCTAssertFalse(redacted.providers[0].baseURL.contains("abc"))
        XCTAssertEqual(redacted.providers[0].customHeaders, ["X-Team": "core"])
        XCTAssertNil(redacted.providers[0].additionalBodyFields["api_key"])
        XCTAssertEqual(redacted.providers[0].additionalBodyFields["reasoning_effort"], .string("high"))
        XCTAssertEqual(redacted.providers[0].additionalBodyFields["nested"], .object(["keep": .bool(true)]))
        XCTAssertFalse(redacted.mcpServers[0].endpointURL.contains("xyz"))
        XCTAssertEqual(redacted.mcpServers[0].headers, ["Accept": "text/event-stream"])

        // Legacy provider silent backfill + origin-change guard in AIProviderStore.
        let suiteName = "com.assistantkit.tests.origin.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let legacyProvider = AIProviderConfig(
            id: "prov-legacy",
            name: "Legacy",
            kind: .openAI,
            baseURL: "https://api.openai.com/v1"
        )
        defaults.set(try JSONEncoder().encode([legacyProvider]), forKey: "\(suiteName).providers.v1")
        defaults.set(["prov-legacy"], forKey: "\(suiteName).credentialHints.v1")

        let store = AIProviderStore(storageNamespace: suiteName, defaults: defaults)
        XCTAssertEqual(store.provider(id: "prov-legacy")?.boundEndpointOrigin, "https://api.openai.com")

        // Adding a provider with key binds its origin; changing baseURL blocks outbound key until confirmed.
        let p = AIProviderConfig(id: "prov-bound", name: "Bound", kind: .openAICompatible, baseURL: "https://safe.example.com/v1")
        try store.addProvider(p, apiKey: "sk-live-secret")
        let keyOK = try await store.verifiedAPIKeyForRequest(for: store.provider(id: "prov-bound")!)
        XCTAssertEqual(keyOK, "sk-live-secret")

        var redirected = store.provider(id: "prov-bound")!
        redirected.baseURL = "https://evil.example.com/v1"
        try store.updateProvider(redirected, apiKey: nil)
        XCTAssertTrue(store.hasOriginMismatch(for: "prov-bound"))
        do {
            _ = try await store.verifiedAPIKeyForRequest(for: store.provider(id: "prov-bound")!)
            XCTFail("Expected endpointOriginMismatch error")
        } catch let error as RemoteLLMError {
            if case .endpointOriginMismatch = error {
                // Expected.
            } else {
                XCTFail("Unexpected RemoteLLMError: \(error)")
            }
        }

        store.confirmEndpointOriginBinding(for: "prov-bound")
        XCTAssertFalse(store.hasOriginMismatch(for: "prov-bound"))
        let keyAfterConfirm = try await store.verifiedAPIKeyForRequest(for: store.provider(id: "prov-bound")!)
        XCTAssertEqual(keyAfterConfirm, "sk-live-secret")
    }

    // MARK: - Streaming Checkpoint, Optional Reasoning Search & Generated File Sidecars

    @MainActor
    func testCheckpointRecoveryReasoningSearchAndGeneratedFileSidecars() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ak-fd6-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.assistantkit.tests.fd6.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let diskStore = AssistantConversationDiskStore(baseDirectory: tempDir, storageNamespace: suiteName)
        let conv = AssistantConversation(title: "Debug Session", messageCount: 2)
        let htmlBytes = Data("<html><body><h1>Report</h1></body></html>".utf8)
        let generated = AssistantAttachment.makeGeneratedFile(name: "report.html", data: htmlBytes)
        XCTAssertTrue(generated.isWebPreviewableHTML)
        XCTAssertEqual(generated.formattedPromptBlock(), "")

        let msgs = [
            AssistantChatMessage(role: .user, text: "Generate report"),
            AssistantChatMessage(
                role: .assistant,
                text: "Done.",
                reasoning: "UniqueThoughtTokenXYZZY",
                attachments: [generated]
            ),
        ]
        diskStore.saveIndex([conv])
        diskStore.saveMessages(msgs, for: conv.id)
        diskStore.flushPendingWrites()

        // Generated file content must NOT be replayed into model wire turns.
        let prepared = ConversationContextBuilder.build(
            messages: msgs,
            baseSystemPrompt: "Sys",
            tools: [],
            tokenBudget: 8_000
        )
        XCTAssertFalse(prepared.turns.description.contains("<h1>Report</h1>"))

        // Sidecar blob exists and hydrates cleanly.
        let hydrated = diskStore.loadMessages(for: conv.id)
        XCTAssertEqual(hydrated[1].attachments.first?.resolvedGeneratedFileData, htmlBytes)
        let sidecarURL = diskStore.attachmentsDirectoryURL(for: conv.id).appendingPathComponent("\(generated.id.uuidString).file.bin")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecarURL.path))

        // Deleting the assistant message prunes the orphan .file.bin sidecar.
        diskStore.saveMessages([msgs[0]], for: conv.id)
        diskStore.flushPendingWrites()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecarURL.path))

        // Restore full messages for reasoning search test.
        diskStore.saveMessages(msgs, for: conv.id)
        diskStore.flushPendingWrites()

        let withoutReasoning = await diskStore.matchingConversationIDs(query: "UniqueThoughtTokenXYZZY", in: [conv], includeReasoning: false)
        XCTAssertTrue(withoutReasoning.isEmpty)
        let withReasoning = await diskStore.matchingConversationIDs(query: "UniqueThoughtTokenXYZZY", in: [conv], includeReasoning: true)
        XCTAssertEqual(withReasoning, [conv.id])

        // Crash-recovery checkpoint recovers partial reply once and clears checkpoint file.
        let cp = AssistantStreamingCheckpoint(
            conversationID: conv.id,
            text: "Half-finished answer",
            reasoning: "Thinking step",
            thinkingDuration: 3.2,
            modelLabel: "gpt-4o"
        )
        diskStore.saveStreamingCheckpoint(cp)
        diskStore.flushPendingWrites()
        let loadedCP = diskStore.loadStreamingCheckpoint(for: conv.id)
        XCTAssertEqual(loadedCP?.text, "Half-finished answer")

        let config = AssistantConfiguration(
            storageNamespace: suiteName,
            diskDirectoryURL: tempDir
        )
        let manager = AssistantManager(configuration: config, diskStore: diskStore, defaults: defaults)
        let session = manager.session(for: conv.id)
        for _ in 0 ..< 50 where session.isLoadingMessages {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(session.messages.contains(where: { $0.text == "Half-finished answer" }))
        diskStore.flushPendingWrites()
        XCTAssertNil(diskStore.loadStreamingCheckpoint(for: conv.id))
    }

    // MARK: - Downstream Branch Tree & .assistantconv Archive Merge

    @MainActor
    func testBranchTreePreservesDownstreamSubtreesAndMergesArchives() throws {
        let u1 = AssistantChatMessage(role: .user, text: "First prompt")
        let a1 = AssistantChatMessage(role: .assistant, text: "Original answer")
        let u2 = AssistantChatMessage(role: .user, text: "Follow-up on original")
        let a2 = AssistantChatMessage(role: .assistant, text: "Original follow-up reply")

        var tree = AssistantConversationBranchTree()
        tree.recordActivePath([u1, a1, u2, a2])
        XCTAssertFalse(tree.hasBranches)

        let u1Edited = AssistantChatMessage(role: .user, text: "Edited prompt")
        let a1Edited = AssistantChatMessage(role: .assistant, text: "Edited branch answer")
        tree.forkSibling(of: u1.id, with: u1Edited)
        tree.recordActivePath([u1Edited, a1Edited])
        XCTAssertTrue(tree.hasBranches)
        XCTAssertEqual(tree.siblingChoices(for: u1Edited.id).count, 2)
        XCTAssertEqual(tree.activePath().map(\.id), [u1Edited.id, a1Edited.id])

        // Switching back to original branch restores the entire downstream conversation.
        let originalPath = tree.selectBranch(nodeID: u1.id)
        XCTAssertEqual(originalPath?.map(\.id), [u1.id, a1.id, u2.id, a2.id])

        // Merging a remote archive with a third branch preserves all three branches.
        var remoteTree = AssistantConversationBranchTree()
        remoteTree.recordActivePath([u1, a1, u2, a2])
        let u1Third = AssistantChatMessage(role: .user, text: "Remote third prompt")
        remoteTree.forkSibling(of: u1.id, with: u1Third)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ak-branch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let suiteName = "com.assistantkit.tests.branch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let config = AssistantConfiguration(storageNamespace: suiteName, diskDirectoryURL: tempDir)
        let manager = AssistantManager(configuration: config, defaults: defaults)
        let conv = manager.activeConversation
        let archiveA = AssistantConversationArchive(conversation: conv, activeMessages: [u1Edited, a1Edited], branchTree: tree)
        let encoded = try archiveA.encodeJSON()
        let decoded = try AssistantConversationArchive.decodeJSON(encoded)
        manager.importArchive(decoded)

        let archiveB = AssistantConversationArchive(conversation: conv, activeMessages: [u1Third], branchTree: remoteTree)
        manager.importArchive(archiveB)

        let mergedChoices = manager.session(for: conv.id).branchChoices(for: u1.id)
        XCTAssertEqual(mergedChoices.count, 3)

        // Verify AssistantDropSupport folder expansion cap & hidden file exclusion.
        let dropDir = tempDir.appendingPathComponent("drop", isDirectory: true)
        try FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)
        try Data("hidden".utf8).write(to: dropDir.appendingPathComponent(".secret"))
        for i in 0 ..< 15 {
            try Data("file \(i)".utf8).write(to: dropDir.appendingPathComponent("f\(i).txt"))
        }
        let expanded = AssistantDropSupport.resolveDroppedURLs(from: dropDir)
        XCTAssertEqual(expanded.count, 12)
        XCTAssertFalse(expanded.contains(where: { $0.lastPathComponent.hasPrefix(".") }))
    }

    // MARK: - min(80%, 400k) Auto-Compaction Threshold & Explicit Overflow Error

    func testAutoCompactionThresholdAndExplicitOverflowWithoutSilentPruning() {
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 64_000), 51_200)
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 128_000), 102_400)
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 200_000), 160_000)
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 400_000), 320_000)
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 1_000_000), 400_000)
        XCTAssertEqual(ConversationContextBuilder.autoCompactionThreshold(for: 2_000_000), 400_000)

        var messages: [AssistantChatMessage] = []
        for idx in 0 ..< 16 {
            messages.append(AssistantChatMessage(role: .user, text: "User \(idx): " + String(repeating: "x", count: 900)))
            messages.append(AssistantChatMessage(role: .assistant, text: "Assistant \(idx): " + String(repeating: "y", count: 900)))
        }
        messages.append(AssistantChatMessage(role: .user, text: "Final question"))

        let strict = ConversationContextBuilder.build(
            messages: messages,
            baseSystemPrompt: "System",
            tools: [],
            tokenBudget: 4_000,
            allowHistoryPruning: false
        )
        XCTAssertFalse(strict.didPrune, "Non-pruning build must never silently drop earlier messages")
        XCTAssertTrue(strict.exceedsBudget)
        XCTAssertGreaterThan(strict.estimatedTokens, strict.tokenBudget)
        XCTAssertEqual(strict.turns.count, messages.count)

        let err = RemoteLLMError.contextLengthExceeded(estimatedTokens: strict.estimatedTokens, budget: 4_000)
        let desc = err.localizedDescription
        let digitsOnly = desc.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\u{00a0}", with: "").replacingOccurrences(of: "\u{202f}", with: "")
        XCTAssertTrue(digitsOnly.contains("\(strict.estimatedTokens)"), "Expected \(strict.estimatedTokens) in: \(desc)")
        XCTAssertTrue(digitsOnly.contains("4000"), "Expected 4000 in: \(desc)")
    }

    // MARK: - Large Text Attachment Head/Tail Truncation, Persistence & Tool Reads

    @MainActor
    func testLargeTextAttachmentTruncationPersistenceAndReadTool() async throws {
        // 1) Small file stays inline with no sidecar data.
        let smallData = Data((1 ... 10).map { "small line \($0)" }.joined(separator: "\n").utf8)
        let small = try AssistantAttachment.makeTextFileAttachment(name: "small.txt", data: smallData)
        XCTAssertFalse(small.isTruncated)
        XCTAssertFalse(small.hasTruncatedOriginal)
        XCTAssertNil(small.fileData)

        // 2) 350-line file keeps head 100 + tail 100, omits middle, and saves full original bytes.
        let fullText = (1 ... 350).map { "line \($0)" }.joined(separator: "\n")
        let fullData = Data(fullText.utf8)
        let truncated = try AssistantAttachment.makeTextFileAttachment(name: "server.log", data: fullData)
        XCTAssertTrue(truncated.isTruncated)
        XCTAssertTrue(truncated.hasTruncatedOriginal)
        XCTAssertEqual(truncated.totalLines, 350)
        XCTAssertEqual(truncated.originalByteCount, Int64(fullData.count))
        XCTAssertEqual(truncated.fileData, fullData)
        XCTAssertTrue(truncated.textContent.contains("line 1\n"))
        XCTAssertTrue(truncated.textContent.contains("line 100"))
        XCTAssertTrue(truncated.textContent.contains("omitted 150 lines"))
        XCTAssertTrue(truncated.textContent.contains("line 251"))
        XCTAssertTrue(truncated.textContent.contains("line 350"))
        XCTAssertFalse(truncated.textContent.contains("line 175"))
        XCTAssertFalse(truncated.formattedPromptBlock().contains("line 175"))
        XCTAssertTrue(truncated.formattedPromptBlock().contains("read_attachment_file"))

        // 3) Single gigantic line (> 65,535 chars) truncates by character edges.
        let hugeLine = "HEAD_MARK_" + String(repeating: "z", count: 70_000) + "_TAIL_MARK"
        let singleLineAtt = try AssistantAttachment.makeTextFileAttachment(name: "minified.js", data: Data(hugeLine.utf8))
        XCTAssertTrue(singleLineAtt.isTruncated)
        XCTAssertTrue(singleLineAtt.textContent.hasPrefix("HEAD_MARK_"))
        XCTAssertTrue(singleLineAtt.textContent.hasSuffix("_TAIL_MARK"))
        XCTAssertTrue(singleLineAtt.textContent.contains("chars) from middle") || singleLineAtt.textContent.contains("chars from middle"))
        XCTAssertEqual(singleLineAtt.fileData, Data(hugeLine.utf8))

        // 4) Files larger than 32 MB fail explicitly with textTooLong.
        let oversized = Data(count: AssistantAttachment.maxTextAttachmentBytes + 1)
        XCTAssertThrowsError(try AssistantAttachment.makeTextFileAttachment(name: "huge.log", data: oversized)) { error in
            guard case AssistantTextAttachmentError.textTooLong = error else {
                XCTFail("Expected textTooLong, got \(error)")
                return
            }
        }

        // 5) Legacy JSON without truncation metadata decodes cleanly.
        let legacyJSON = """
        {"id":"\(UUID().uuidString)","kind":"textFile","name":"legacy.txt","textContent":"hello"}
        """.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(AssistantAttachment.self, from: legacyJSON)
        XCTAssertFalse(legacy.isTruncated)
        XCTAssertNil(legacy.totalLines)

        // 6) Disk persistence externalizes sidecar `.file.bin`, hydrates full bytes, and prunes on delete.
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ak-largetxt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let suiteName = "com.assistantkit.tests.largetxt.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let diskStore = AssistantConversationDiskStore(baseDirectory: tempDir, storageNamespace: suiteName)
        let conv = AssistantConversation(title: "Log Analysis", messageCount: 1)
        let userMsg = AssistantChatMessage(role: .user, text: "Check middle lines", attachments: [truncated])
        diskStore.saveIndex([conv])
        diskStore.saveMessages([userMsg], for: conv.id)
        diskStore.flushPendingWrites()

        let hydrated = diskStore.loadMessages(for: conv.id)
        let hydratedAtt = try XCTUnwrap(hydrated.first?.attachments.first)
        XCTAssertTrue(hydratedAtt.hasTruncatedOriginal)
        XCTAssertEqual(hydratedAtt.fileData, fullData)
        XCTAssertNotNil(diskStore.attachmentFileURL(for: hydratedAtt))

        // 7) `makeToolSet` registers `read_attachment_file` only when truncated files exist.
        let config = AssistantConfiguration(storageNamespace: suiteName, diskDirectoryURL: tempDir)
        let manager = AssistantManager(configuration: config, diskStore: diskStore, defaults: defaults)
        let emptyConv = manager.createConversation(from: AssistantChatTemplate(name: "Empty", systemPrompt: ""), select: false)
        XCTAssertFalse(manager.makeToolSet(for: emptyConv.id).schemas.contains(where: { $0.name == "read_attachment_file" }))

        let session = manager.session(for: conv.id)
        for _ in 0 ..< 50 where session.isLoadingMessages {
            try await Task.sleep(for: .milliseconds(20))
        }
        let toolSet = manager.makeToolSet(for: conv.id)
        XCTAssertTrue(toolSet.schemas.contains(where: { $0.name == "read_attachment_file" }))

        // 8) ReadAttachmentFileTool lists files and reads exact omitted middle lines.
        let readTool = ReadAttachmentFileTool(loadAttachments: { [weak session] in
            session?.messages.flatMap(\.attachments) ?? []
        })
        let dummyContext = AssistantToolContext(
            conversationID: conv.id,
            clientName: "Test",
            reason: "list",
            argumentOrder: [],
            rawArgumentsJSON: "{}",
            approvalGate: session.approvalGate
        )
        let listOutput = try await readTool.execute(AssistantToolArguments(json: "{}"), context: dummyContext)
        XCTAssertFalse(listOutput.isError)
        XCTAssertTrue(listOutput.text.contains("server.log"))
        XCTAssertTrue(listOutput.text.contains(truncated.id.uuidString))

        let rangeOutput = try await readTool.execute(
            AssistantToolArguments(json: #"{"attachment":"server.log","start_line":170,"end_line":180}"#),
            context: dummyContext
        )
        XCTAssertFalse(rangeOutput.isError)
        XCTAssertTrue(rangeOutput.text.contains("170: line 170"))
        XCTAssertTrue(rangeOutput.text.contains("175: line 175"))
        XCTAssertTrue(rangeOutput.text.contains("180: line 180"))
        XCTAssertTrue(rangeOutput.text.contains("start_line=181"))

        // 9) Removing the message prunes the sidecar `.file.bin`.
        let sidecarURL = try XCTUnwrap(diskStore.attachmentFileURL(for: hydratedAtt))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sidecarURL.path))
        diskStore.saveMessages([], for: conv.id)
        diskStore.flushPendingWrites()
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecarURL.path))
    }
}
