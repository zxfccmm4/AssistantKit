//
//  AssistantMCP.swift
//  AssistantKit
//
//  Zero-dependency Model Context Protocol (MCP) JSON-RPC 2.0 client over
//  Streamable HTTP / SSE. Discovered remote tools bridge directly into
//  `AssistantTool` and automatically participate in `AssistantApprovalGate`.
//

import Foundation
import Observation

// MARK: - Server Configuration & Descriptors

public nonisolated enum AssistantMCPTransport: String, Codable, CaseIterable, Hashable, Sendable {
    case streamableHTTP
    case sse
}

public nonisolated struct AssistantMCPServerConfig: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var endpointURL: String
    public var transport: AssistantMCPTransport
    public var headers: [String: String]
    public var isEnabled: Bool
    public var requireApproval: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        endpointURL: String,
        transport: AssistantMCPTransport = .streamableHTTP,
        headers: [String: String] = [:],
        isEnabled: Bool = true,
        requireApproval: Bool = true
    ) {
        self.id = id
        self.name = name
        self.endpointURL = endpointURL
        self.transport = transport
        self.headers = headers
        self.isEnabled = isEnabled
        self.requireApproval = requireApproval
    }
}

public nonisolated struct AssistantMCPToolDescriptor: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { "\(serverID.uuidString):\(name)" }
    public let serverID: UUID
    public let serverName: String
    public let name: String
    public let description: String
    public let inputSchema: AssistantJSONValue

    public init(
        serverID: UUID,
        serverName: String,
        name: String,
        description: String,
        inputSchema: AssistantJSONValue
    ) {
        self.serverID = serverID
        self.serverName = serverName
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

public nonisolated enum AssistantMCPError: LocalizedError, Sendable {
    case invalidEndpoint(String)
    case httpStatus(Int, String)
    case invalidJSONRPCResponse
    case rpcError(code: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidEndpoint(raw):
            return String(localized: "Invalid MCP server URL: \(raw)", bundle: .module)
        case let .httpStatus(code, body):
            return body.isEmpty ? "MCP HTTP \(code)" : "MCP HTTP \(code): \(body)"
        case .invalidJSONRPCResponse:
            return String(localized: "The MCP server returned an unreadable JSON-RPC response.", bundle: .module)
        case let .rpcError(code, message):
            return "MCP error (\(code)): \(message)"
        }
    }
}

// MARK: - Wire JSON-RPC 2.0 Client

public nonisolated struct AssistantMCPClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Initializes the MCP session (optional handshake) and lists advertised tools.
    public func listTools(server: AssistantMCPServerConfig) async throws -> [AssistantMCPToolDescriptor] {
        let sessionID = try? await initialize(server: server)
        let result = try await sendJSONRPC(
            server: server,
            sessionID: sessionID,
            method: "tools/list",
            params: [:]
        )
        guard let toolsArray = result["tools"]?.array else {
            return []
        }
        return toolsArray.compactMap { item -> AssistantMCPToolDescriptor? in
            guard let name = item["name"]?.string, !name.isEmpty else { return nil }
            let desc = item["description"]?.string ?? ""
            let schema = Self.normalizedObjectSchema(item["inputSchema"])
            return AssistantMCPToolDescriptor(
                serverID: server.id,
                serverName: server.name,
                name: name,
                description: desc,
                inputSchema: schema
            )
        }
    }

    /// Executes a remote MCP tool and returns flattened text content.
    public func callTool(
        server: AssistantMCPServerConfig,
        toolName: String,
        arguments: [String: Any]
    ) async throws -> AssistantToolOutput {
        let sessionID = try? await initialize(server: server)
        let result = try await sendJSONRPC(
            server: server,
            sessionID: sessionID,
            method: "tools/call",
            params: [
                "name": toolName,
                "arguments": arguments,
            ]
        )

        let isError = result["isError"]?.bool ?? false
        var chunks: [String] = []
        if let content = result["content"]?.array {
            for item in content {
                if let text = item["text"]?.string, !text.isEmpty {
                    chunks.append(text)
                } else if let uri = item["resource"]?["uri"]?.string {
                    let resText = item["resource"]?["text"]?.string ?? uri
                    chunks.append(resText)
                }
            }
        }
        let body = chunks.isEmpty
            ? result.encodedString(pretty: true)
            : chunks.joined(separator: "\n")
        return AssistantToolOutput(text: body, isError: isError)
    }

    private func initialize(server: AssistantMCPServerConfig) async throws -> String? {
        let (_, sessionID) = try await sendJSONRPCWithHeaders(
            server: server,
            sessionID: nil,
            method: "initialize",
            params: [
                "protocolVersion": "2025-03-26",
                "capabilities": [:],
                "clientInfo": [
                    "name": "AssistantKit",
                    "version": "1.0",
                ],
            ]
        )
        return sessionID
    }

    private func sendJSONRPC(
        server: AssistantMCPServerConfig,
        sessionID: String?,
        method: String,
        params: [String: Any]
    ) async throws -> AssistantJSONValue {
        let (value, _) = try await sendJSONRPCWithHeaders(
            server: server,
            sessionID: sessionID,
            method: method,
            params: params
        )
        return value
    }

    private func sendJSONRPCWithHeaders(
        server: AssistantMCPServerConfig,
        sessionID: String?,
        method: String,
        params: [String: Any]
    ) async throws -> (AssistantJSONValue, String?) {
        let trimmed = server.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            throw AssistantMCPError.invalidEndpoint(server.endpointURL)
        }

        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": UUID().uuidString,
            "method": method,
            "params": params,
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID, !sessionID.isEmpty {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        for (key, value) in server.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AssistantMCPError.invalidJSONRPCResponse
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let body = String(data: data.prefix(512), encoding: .utf8) ?? ""
            throw AssistantMCPError.httpStatus(http.statusCode, body)
        }

        let nextSessionID = http.value(forHTTPHeaderField: "Mcp-Session-Id") ?? sessionID
        let parsed = try Self.extractJSONRPCResult(from: data)
        return (parsed, nextSessionID)
    }

    /// Parses either a direct JSON-RPC payload or an SSE `data:` framed payload.
    public static func extractJSONRPCResult(from data: Data) throws -> AssistantJSONValue {
        if let decoded = try? JSONDecoder().decode(AssistantJSONValue.self, from: data) {
            return try unwrapRPCEnvelope(decoded)
        }

        guard let text = String(data: data, encoding: .utf8) else {
            throw AssistantMCPError.invalidJSONRPCResponse
        }
        var lastDataPayload: Data?
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("data:") else { continue }
            let body = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if !body.isEmpty, body != "[DONE]", let jsonData = body.data(using: .utf8) {
                lastDataPayload = jsonData
            }
        }
        guard let lastDataPayload,
              let decoded = try? JSONDecoder().decode(AssistantJSONValue.self, from: lastDataPayload)
        else {
            throw AssistantMCPError.invalidJSONRPCResponse
        }
        return try unwrapRPCEnvelope(decoded)
    }

    private static func unwrapRPCEnvelope(_ envelope: AssistantJSONValue) throws -> AssistantJSONValue {
        if let error = envelope["error"] {
            let code = error["code"]?.int ?? -1
            let message = error["message"]?.string ?? "Unknown MCP error"
            throw AssistantMCPError.rpcError(code: code, message: message)
        }
        if let result = envelope["result"] {
            return result
        }
        throw AssistantMCPError.invalidJSONRPCResponse
    }

    /// Ensures tool input schemas always have a root `type: "object"` structure.
    public static func normalizedObjectSchema(_ raw: AssistantJSONValue?) -> AssistantJSONValue {
        guard case var .object(dict) = raw else {
            return .object(["type": .string("object"), "properties": .object([:])])
        }
        if dict["type"] == nil {
            dict["type"] = .string("object")
        }
        if dict["properties"] == nil {
            dict["properties"] = .object([:])
        }
        return .object(dict)
    }
}

// MARK: - AssistantTool Bridge

public final class AssistantMCPTool: AssistantTool, @unchecked Sendable {
    public let server: AssistantMCPServerConfig
    public let descriptor: AssistantMCPToolDescriptor
    private let client: AssistantMCPClient

    public let functionName: String
    public let displayName: String
    public let activeStatusText: String
    public let systemImage = "puzzlepiece.extension"
    public let groupID = AssistantToolGroupDescriptor.mcpGroupID
    public let access: AssistantToolAccess
    public let schema: LLMToolSchema

    public init(
        server: AssistantMCPServerConfig,
        descriptor: AssistantMCPToolDescriptor,
        client: AssistantMCPClient = AssistantMCPClient()
    ) {
        self.server = server
        self.descriptor = descriptor
        self.client = client
        let sanitizedServer = server.name
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9_]+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let prefix = sanitizedServer.isEmpty ? "mcp" : "mcp_\(sanitizedServer)"
        self.functionName = "\(prefix)__\(descriptor.name)"
        self.displayName = "\(server.name): \(descriptor.name)"
        self.activeStatusText = String(localized: "Running \(descriptor.name)…", bundle: .module)
        self.access = server.requireApproval ? .approvalGated : .readOnly

        self.schema = LLMToolSchema(
            name: functionName,
            description: descriptor.description.isEmpty
                ? "MCP tool \(descriptor.name) on \(server.name)"
                : "[\(server.name)] \(descriptor.description)",
            inputSchema: descriptor.inputSchema
        )
    }

    public func riskAssessment(for _: AssistantToolArguments) -> AssistantRiskAssessment {
        server.requireApproval
            ? AssistantRiskAssessment(
                level: .modify,
                reasons: [String(localized: "Calls external MCP server \(server.name)", bundle: .module)]
            )
            : AssistantRiskAssessment(level: .readOnly)
    }

    public func execute(
        _ arguments: AssistantToolArguments,
        context: AssistantToolContext
    ) async throws -> AssistantToolOutput {
        if access == .approvalGated, let gate = context.approvalGate {
            let decision = await gate.request(
                AssistantApprovalRequest(
                    conversationID: context.conversationID,
                    client: context.clientName,
                    toolName: functionName,
                    title: displayName,
                    icon: systemImage,
                    reason: context.reason,
                    detail: server.endpointURL,
                    argumentsJSON: context.rawArgumentsJSON,
                    argumentOrder: context.argumentOrder,
                    risk: riskAssessment(for: arguments)
                )
            )
            if decision == .deny {
                throw AssistantToolError.denied
            }
        }
        return try await client.callTool(
            server: server,
            toolName: descriptor.name,
            arguments: arguments.decodedDictionary()
        )
    }
}

// MARK: - Observable MCP Service

@MainActor
@Observable
public final class AssistantMCPService {
    public private(set) var servers: [AssistantMCPServerConfig] = []
    public private(set) var discoveredTools: [UUID: [AssistantMCPToolDescriptor]] = [:]
    public private(set) var lastErrors: [UUID: String] = [:]
    public private(set) var refreshingServerIDs: Set<UUID> = []

    private let storageKey: String
    private let defaults: UserDefaults
    private let client: AssistantMCPClient

    public init(
        storageNamespace: String = AssistantConfiguration.default.storageNamespace,
        defaults: UserDefaults = .standard,
        client: AssistantMCPClient = AssistantMCPClient()
    ) {
        self.storageKey = "\(storageNamespace).mcpServers.v1"
        self.defaults = defaults
        self.client = client

        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([AssistantMCPServerConfig].self, from: data)
        {
            self.servers = decoded
        }
    }

    public var enabledToolCount: Int {
        servers.filter(\.isEnabled).reduce(0) { acc, server in
            acc + (discoveredTools[server.id]?.count ?? 0)
        }
    }

    @discardableResult
    public func upsert(_ server: AssistantMCPServerConfig) -> AssistantMCPServerConfig {
        if let idx = servers.firstIndex(where: { $0.id == server.id }) {
            servers[idx] = server
        } else {
            servers.append(server)
        }
        persist()
        return server
    }

    public func delete(id: UUID) {
        servers.removeAll { $0.id == id }
        discoveredTools.removeValue(forKey: id)
        lastErrors.removeValue(forKey: id)
        persist()
    }

    public func toggleEnabled(id: UUID) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].isEnabled.toggle()
        persist()
    }

    public func refreshTools(for serverID: UUID) async {
        guard let server = servers.first(where: { $0.id == serverID }) else { return }
        refreshingServerIDs.insert(serverID)
        lastErrors.removeValue(forKey: serverID)
        defer { refreshingServerIDs.remove(serverID) }

        do {
            let tools = try await client.listTools(server: server)
            discoveredTools[serverID] = tools
        } catch {
            lastErrors[serverID] = error.localizedDescription
        }
    }

    public func refreshAllEnabledServers() async {
        for server in servers where server.isEnabled {
            await refreshTools(for: server.id)
        }
    }

    /// Instantiates live `AssistantTool` wrappers for all enabled MCP servers.
    public func makeAssistantTools() -> [any AssistantTool] {
        var result: [any AssistantTool] = []
        for server in servers where server.isEnabled {
            let descriptors = discoveredTools[server.id] ?? []
            for descriptor in descriptors {
                result.append(AssistantMCPTool(server: server, descriptor: descriptor, client: client))
            }
        }
        return result
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
