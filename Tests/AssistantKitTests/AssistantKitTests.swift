@testable import AssistantKit
@testable import AssistantUI
import Foundation
import XCTest

@MainActor
final class AssistantKitTests: XCTestCase {
    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suite = "AssistantKitTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    private func makeTempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testToolReasonInjectionAndStripping() {
        let schema = LLMToolSchema(
            name: "read_file",
            description: "Read a file",
            inputSchema: [
                "type": "object",
                "properties": [
                    "path": ["type": "string"],
                ],
                "required": ["path"],
            ]
        )

        let augmented = AssistantToolReason.adding(to: schema)
        XCTAssertNotNil(augmented)
        let jsonVal = augmented?.inputSchemaJSONValue()
        XCTAssertNotNil(jsonVal?["properties"]?["reason"])

        let split = AssistantToolReason.split(#"{"path":"/etc/hosts","reason":"Inspect host mapping"}"#)
        XCTAssertEqual(split.reason, "Inspect host mapping")
        XCTAssertFalse(split.arguments.contains("reason"))
        let cleaned = AssistantToolArguments(json: split.arguments).decodedJSONValue()
        XCTAssertEqual(cleaned["path"]?.string, "/etc/hosts")
    }

    func testToolArgumentOrderPreservesSchemaThenWireKeys() {
        let raw = #"{"extra_b":2,"path":"/tmp","extra_a":1,"reason":"Why"}"#
        let ordered = AssistantToolArgumentOrder.order(schema: ["reason", "path"], arguments: raw)
        XCTAssertEqual(ordered, ["reason", "path", "extra_b", "extra_a"])
    }

    func testToolSetSnapshotsAndStripsNullValues() {
        final class EchoTool: AssistantTool, @unchecked Sendable {
            let functionName = "echo"
            let displayName = "Echo"
            let activeStatusText = "Echoing…"
            let systemImage = "terminal"
            let groupID = "ops"
            let access: AssistantToolAccess = .readOnly
            let argumentOrder = ["reason", "text"]
            let schema = LLMToolSchema(
                name: "echo",
                description: "Echo text",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string"],
                        "flag": ["type": "string"],
                    ],
                    "required": ["text"],
                ]
            )
            func execute(_ arguments: AssistantToolArguments, context _: AssistantToolContext) async throws -> AssistantToolOutput {
                AssistantToolOutput(text: arguments.decodedJSONValue()["text"]?.string ?? "")
            }
        }

        let toolSet = AssistantToolSet(tools: [EchoTool()], injectReason: true)
        let call = LLMToolCall(id: "call_1", name: "echo", argumentsJSON: #"{"reason":"Verify","text":"hello","flag":null}"#)
        let resolved = toolSet.resolve(call)
        XCTAssertNotNil(resolved)
        XCTAssertEqual(resolved?.reason, "Verify")
        XCTAssertEqual(resolved?.arguments.decodedJSONValue()["text"]?.string, "hello")
        XCTAssertNil(resolved?.arguments.decodedJSONValue()["flag"])
    }

    func testApprovalGateApproveAndCancellationDenial() async {
        let gate = AssistantApprovalGate()
        var resolvedEvents: [AssistantApprovalDecision] = []
        gate.onResolveDecision = { _, decision in
            resolvedEvents.append(decision)
        }

        let convID = UUID()
        let req = AssistantApprovalRequest(
            conversationID: convID,
            client: "TestApp",
            toolName: "run_script",
            title: "Run cleanup",
            detail: "rm -rf /tmp/cache",
            risk: AssistantRiskAssessment(level: .destructive, reasons: ["Deletes directory"])
        )

        let waitTask = Task { @MainActor in
            await gate.request(req)
        }
        await Task.yield()
        XCTAssertTrue(gate.hasPendingRequest)
        gate.resolve(req.id, with: .approve)
        let decision = await waitTask.value
        XCTAssertEqual(decision, .approve)
        XCTAssertEqual(resolvedEvents, [.approve])
        XCTAssertFalse(gate.hasPendingRequest)

        let cancelTask = Task { @MainActor in
            await gate.request(req)
        }
        await Task.yield()
        XCTAssertTrue(gate.hasPendingRequest)
        cancelTask.cancel()
        let cancelledDecision = await cancelTask.value
        XCTAssertEqual(cancelledDecision, .deny)
        XCTAssertFalse(gate.hasPendingRequest)
    }

    func testContextBuilderCompactionAndBudgetPruning() {
        let u1 = AssistantChatMessage(role: .user, text: "Old turn question")
        let a1 = AssistantChatMessage(role: .assistant, text: "Old turn answer")
        let u2 = AssistantChatMessage(role: .user, text: "Latest question")

        let prepared = ConversationContextBuilder.build(
            messages: [u1, a1, u2],
            baseSystemPrompt: "Base instructions",
            tools: [],
            tokenBudget: 8_000,
            compactedSummary: "Earlier summary facts.",
            compactedUpToMessageID: a1.id
        )

        XCTAssertTrue(prepared.didCompact)
        XCTAssertTrue(prepared.systemPrompt.contains("Earlier summary facts."))
        XCTAssertEqual(prepared.turns.count, 1)
    }

    func testTranscriptBuilderOperationCardsAndOutputPreview() {
        let longOutput = (1 ... 100).map { "line \($0)" }.joined(separator: "\n")
        let exec = AssistantToolExecution(
            callID: "c1",
            toolName: "run_command",
            argumentsJSON: #"{"command":"uptime","sudo":true,"targets":["prod-1","prod-2"]}"#,
            reason: "Check load",
            output: longOutput,
            isError: false,
            status: .succeeded,
            targets: ["prod-1", "prod-2"],
            durationMs: 42
        )
        let msgs = [
            AssistantChatMessage(role: .user, text: "Check server load"),
            AssistantChatMessage(role: .toolCall, text: "Run command", toolExecution: exec),
            AssistantChatMessage(role: .assistant, text: "Load is healthy."),
        ]

        let settled = AssistantTranscriptBuilder.buildSettled(
            messages: msgs,
            showsInlineSteps: true,
            operationToolNames: ["run_command"]
        )
        let summaries = settled.entries.compactMap { entry -> AssistantActivitySummary? in
            if case let .activity(s) = entry { return s }
            return nil
        }
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries[0].operations.count, 1)
        let op = summaries[0].operations[0]
        XCTAssertTrue(op.elevated)
        XCTAssertEqual(op.targets, ["prod-1", "prod-2"])
        let preview = op.outputPreview(maxLines: 10)
        XCTAssertEqual(preview.remainingLines, 90)
    }

    func testSkillMDParserAndStoreLifecycle() {
        let markdown = """
        ---
        name: Disk Check
        description: Check mounted filesystem free space
        version: 1.2.0
        category: storage
        ---

        Run `df -h` and verify usage stays under 85%.
        """
        let parsed = SkillMDParser.parse(markdown)
        XCTAssertEqual(parsed.name, "Disk Check")
        XCTAssertEqual(parsed.category, "storage")
        XCTAssertEqual(parsed.version, "1.2.0")
        XCTAssertTrue(parsed.body.contains("df -h"))

        let rawURL = SkillMDParser.resolveRawURL("https://github.com/owner/repo/blob/main/skills/disk/SKILL.md")
        XCTAssertEqual(rawURL?.absoluteString, "https://raw.githubusercontent.com/owner/repo/main/skills/disk/SKILL.md")

        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AssistantSkillStore(
            storageNamespace: suite,
            builtInSkills: [],
            categories: [AssistantSkillCategoryDescriptor(id: "storage", displayName: "Storage")],
            defaults: defaults
        )
        let imported = store.importFromMarkdown(markdown)
        XCTAssertEqual(imported.category, "storage")
        XCTAssertEqual(store.enabledSkills.count, 1)
        store.toggleEnabled(id: imported.id)
        XCTAssertTrue(store.enabledSkills.isEmpty)
        store.deleteSkill(id: imported.id)
        XCTAssertTrue(store.skills.isEmpty)
    }

    func testLegacyJSONDecodingCompatibility() throws {
        let convJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "title": "Legacy Chat",
          "targetScope": { "hosts": ["web-01"] }
        }
        """
        let conv = try JSONDecoder().decode(AssistantConversation.self, from: Data(convJSON.utf8))
        XCTAssertEqual(conv.customMetadata["targetScope"]?["hosts"]?.array?.first?.string, "web-01")

        let execJSON = """
        {
          "callID": "call_1",
          "toolName": "run_command",
          "argumentsJSON": "{}",
          "output": "ok",
          "isError": false,
          "status": "succeeded",
          "targetHosts": ["db-01"],
          "durationMs": 12
        }
        """
        let exec = try JSONDecoder().decode(AssistantToolExecution.self, from: Data(execJSON.utf8))
        XCTAssertEqual(exec.targets, ["db-01"])

        let attJSON = """
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "kind": "terminalSnapshot",
          "name": "session.log",
          "textContent": "hello"
        }
        """
        let att = try JSONDecoder().decode(AssistantAttachment.self, from: Data(attJSON.utf8))
        XCTAssertEqual(att.kind, .contextSnapshot)
    }

    func testAssistantManagerCRUDAndSearch() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let config = AssistantConfiguration(
            appName: "TestApp",
            assistantName: "Test AI",
            storageNamespace: suite,
            diskDirectoryName: "TestAssistant",
            diskDirectoryURL: tempDir
        )
        let manager = AssistantManager(configuration: config, defaults: defaults)
        let firstID = manager.activeConversationID

        manager.renameConversation(firstID, title: "Kubernetes Audit", icon: "☸️")
        manager.togglePin(firstID)
        XCTAssertTrue(manager.conversation(id: firstID)?.isPinned == true)

        let second = manager.createNewConversation(customMetadata: ["env": .string("staging")])
        XCTAssertEqual(manager.conversations.count, 2)
        XCTAssertEqual(manager.activeConversationID, second.id)

        let searchMatches = await manager.searchConversationIDs(query: "Kubernetes")
        XCTAssertEqual(searchMatches, [firstID])

        let copy = manager.duplicateConversation(firstID)
        XCTAssertNotNil(copy)
        XCTAssertEqual(manager.conversations.count, 3)

        manager.eraseAllConversations()
        XCTAssertEqual(manager.conversations.count, 1)
    }

    func testBalancedEmitterEmitsCompleteText() async {
        actor Collector {
            var pieces: [String] = []
            func append(_ s: String) { pieces.append(s) }
            func joined() -> String { pieces.joined() }
        }
        let collector = Collector()
        let emitter = BalancedEmitter(duration: 0.1, frequency: 20) { chunk in
            await collector.append(chunk)
        }
        await emitter.add("Hello ")
        await emitter.add("AssistantKit!")
        await emitter.flushAndWait()
        let full = await collector.joined()
        XCTAssertEqual(full, "Hello AssistantKit!")
    }

    func testAIProviderIconResolutionUsesBrandAssets() {
        let source = AIProviderIconSource.resolve(for: .openAI)
        if case let .brandAsset(name, _) = source {
            XCTAssertEqual(name, "ai-provider-openai")
        } else {
            XCTFail("Expected brand asset for OpenAI")
        }
    }

    func testDustMetalPipelinesCompileCleanly() {
        // Verifies runtime compilation of all fluid + particle Metal compute and render shaders.
        XCTAssertNotNil(AssistantDustMetalPipelines.shared)
    }

    func testPrivateCloudComputeEntitlementParsingAndMacProfilePath() throws {
        let grantedProfile = Data("""
        CMS-PREFIX<?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.developer.private-cloud-compute</key><true/>
        </dict></dict></plist>CMS-SUFFIX
        """.utf8)
        let deniedProfile = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.developer.private-cloud-compute</key><false/>
        </dict></dict></plist>
        """.utf8)
        let missingProfile = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Entitlements</key><dict/></dict></plist>
        """.utf8)

        XCTAssertTrue(PrivateCloudComputeEntitlement.profileDataGrantsEntitlement(grantedProfile))
        XCTAssertFalse(PrivateCloudComputeEntitlement.profileDataGrantsEntitlement(deniedProfile))
        XCTAssertFalse(PrivateCloudComputeEntitlement.profileDataGrantsEntitlement(missingProfile))

        #if os(macOS)
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let appURL = tempDir.appendingPathComponent("Mock.app", isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.mock</string></dict></plist>
        """
        try infoPlist.write(to: contentsURL.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        try grantedProfile.write(to: contentsURL.appendingPathComponent("embedded.provisionprofile"))

        let mockBundle = try XCTUnwrap(Bundle(url: appURL))
        XCTAssertTrue(PrivateCloudComputeEntitlement.profileGrantsEntitlement(in: mockBundle))
        #endif
    }
}
