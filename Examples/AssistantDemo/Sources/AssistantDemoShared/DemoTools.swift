//
//  DemoTools.swift
//  AssistantDemoShared
//
//  Sample `AssistantTool` implementations demonstrating both read-only tools
//  and approval-gated command tools with risk assessment.
//

import AssistantKit
import Foundation

final class DemoInspectEnvTool: AssistantTool, @unchecked Sendable {
    let functionName = "demo_inspect_env"
    let displayName = String(localized: "Inspect Demo Environment", bundle: .module)
    let activeStatusText = String(localized: "Inspecting environment…", bundle: .module)
    let systemImage = "info.circle"
    let groupID = "demo"
    let access: AssistantToolAccess = .readOnly
    let argumentOrder = ["reason"]

    let schema = LLMToolSchema(
        name: "demo_inspect_env",
        description: "Return basic runtime and host information for Demo verification.",
        inputSchema: [
            "type": "object",
            "properties": [:],
        ]
    )

    func execute(
        _: AssistantToolArguments,
        context _: AssistantToolContext
    ) async throws -> AssistantToolOutput {
        let info = ProcessInfo.processInfo
        #if os(macOS)
        let platformName = "macOS"
        #elseif os(iOS)
        let platformName = "iOS / iPadOS"
        #else
        let platformName = "Apple"
        #endif
        let text = """
        Platform: \(platformName)
        Host: \(info.hostName)
        OS: \(info.operatingSystemVersionString)
        CPUs: \(info.activeProcessorCount)
        Memory: \(ByteCountFormatter.string(fromByteCount: Int64(info.physicalMemory), countStyle: .memory))
        """
        return AssistantToolOutput(
            text: text,
            references: ["https://github.com/zxfccmm4/AssistantKit"]
        )
    }
}

final class DemoRunCommandTool: AssistantTool, @unchecked Sendable {
    let functionName = "demo_run_command"
    let displayName = String(localized: "Run Demo Command", bundle: .module)
    let activeStatusText = String(localized: "Running command…", bundle: .module)
    let systemImage = "terminal"
    let groupID = "demo"
    let access: AssistantToolAccess = .approvalGated
    let argumentOrder = ["reason", "command"]

    let schema = LLMToolSchema(
        name: "demo_run_command",
        description: "Simulate executing a shell command after user approval.",
        inputSchema: [
            "type": "object",
            "properties": [
                "command": [
                    "type": "string",
                    "description": "Shell command to preview and simulate",
                ],
            ],
            "required": ["command"],
        ]
    )

    func riskAssessment(for arguments: AssistantToolArguments) -> AssistantRiskAssessment {
        let cmd = arguments.decodedJSONValue()["command"]?.string ?? ""
        if cmd.contains("rm ") || cmd.contains("sudo") {
            return AssistantRiskAssessment(
                level: .destructive,
                reasons: [String(localized: "Command looks destructive or privileged", bundle: .module)]
            )
        }
        return AssistantRiskAssessment(
            level: .modify,
            reasons: [String(localized: "Runs a demo command after confirmation", bundle: .module)]
        )
    }

    func execute(
        _ arguments: AssistantToolArguments,
        context: AssistantToolContext
    ) async throws -> AssistantToolOutput {
        let command = arguments.decodedJSONValue()["command"]?.string ?? "echo ok"
        if let gate = context.approvalGate {
            let decision = await gate.request(
                AssistantApprovalRequest(
                    conversationID: context.conversationID,
                    client: context.clientName,
                    toolName: functionName,
                    title: displayName,
                    icon: systemImage,
                    reason: context.reason,
                    detail: command,
                    argumentsJSON: context.rawArgumentsJSON,
                    argumentOrder: context.argumentOrder,
                    risk: riskAssessment(for: arguments)
                )
            )
            if decision == .deny {
                throw AssistantToolError.denied
            }
        }

        try await Task.sleep(for: .milliseconds(350))
        #if os(macOS)
        let productName = "macOS"
        #elseif os(iOS)
        let productName = "iOS"
        #else
        let productName = "AppleOS"
        #endif
        let simulatedOutput = """
        $ \(command)
        ProductName:        \(productName)
        BuildVersion:       DemoSimulated
        Status:             OK (approved & executed in sandboxed Demo mode)
        """
        return AssistantToolOutput(text: simulatedOutput)
    }
}
