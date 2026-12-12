//
//  MockLocalServer.swift
//  AssistantDemo
//
//  Lightweight loopback HTTP/1.1 server powered by Apple's `Network` framework:
//  - GET  /v1/models           -> advertises demo vision + text-only models
//  - POST /v1/chat/completions -> streams realistic OpenAI SSE deltas
//                                 (reasoning_content, tool_calls, Markdown prose)
//  - POST /mcp                 -> JSON-RPC 2.0 MCP server (`initialize`,
//                                 `tools/list`, `tools/call`)
//

import Foundation
import Network

public final class MockLocalServer: @unchecked Sendable {
    private static let maxRequestBytes = 16 * 1024 * 1024
    private static let headerSeparator = Data("\r\n\r\n".utf8)
    private static let sseDataPrefix = Data("data: ".utf8)
    private static let sseFrameSuffix = Data("\n\n".utf8)
    private static let sseDoneFrame = Data("data: [DONE]\n\n".utf8)

    private let queue = DispatchQueue(label: "com.assistantkit.demo.mockserver")
    /// Confined exclusively to `queue`.
    private let isoFormatter = ISO8601DateFormatter()
    private var listener: NWListener?
    public private(set) var port: UInt16 = 0

    public var baseURLString: String {
        "http://127.0.0.1:\(port)/v1"
    }

    public var mcpEndpointString: String {
        "http://127.0.0.1:\(port)/mcp"
    }

    public init() {}

    deinit {
        stop()
    }

    public func start() throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Bind strictly to IPv4 loopback (127.0.0.1) so iOS hardware runs stay
        // intra-process without triggering external Local Network prompts or stalls.
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: params, on: .any)
        self.listener = listener

        final class ErrorBox: @unchecked Sendable {
            var error: Error?
        }
        let readySem = DispatchSemaphore(value: 0)
        let errorBox = ErrorBox()

        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let p = listener.port?.rawValue {
                    self?.port = p
                }
                readySem.signal()
            case let .failed(err):
                errorBox.error = err
                readySem.signal()
            default:
                break
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener.start(queue: queue)
        if readySem.wait(timeout: .now() + 3.0) == .timedOut {
            throw NSError(domain: "com.assistantkit.demo.mockserver", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "MockLocalServer listener timed out starting on loopback."
            ])
        }
        if let startError = errorBox.error {
            throw startError
        }
        return port
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - HTTP Connection Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] chunk, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let chunk {
                accumulated.append(chunk)
            }
            if accumulated.count > Self.maxRequestBytes {
                connection.cancel()
                return
            }

            switch self.tryParseHTTPRequest(from: accumulated) {
            case let .parsed(parsed):
                self.route(parsed, on: connection)
                return
            case .malformed:
                connection.cancel()
                return
            case .incomplete:
                break
            }

            if isComplete {
                connection.cancel()
            } else {
                self.receiveRequest(on: connection, buffer: accumulated)
            }
        }
    }

    private struct HTTPRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private enum HTTPParseResult {
        case incomplete
        case malformed
        case parsed(HTTPRequest)
    }

    private func tryParseHTTPRequest(from data: Data) -> HTTPParseResult {
        guard let headerEndRange = data.range(of: Self.headerSeparator) else { return .incomplete }
        let headerData = data[..<headerEndRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return .malformed }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .malformed }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return .malformed }
        let method = String(parts[0])
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0, parsed <= Self.maxRequestBytes else {
                return .malformed
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let bodyStart = headerEndRange.upperBound
        let availableBodyCount = data.count - bodyStart
        guard availableBodyCount >= contentLength else { return .incomplete }

        let body = Data(data[bodyStart ..< (bodyStart + contentLength)])
        return .parsed(HTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    // MARK: - Router

    private func route(_ req: HTTPRequest, on connection: NWConnection) {
        let cleanPath = req.path.split(separator: "?").first.map(String.init) ?? req.path
        switch (req.method.uppercased(), cleanPath) {
        case ("GET", "/v1/models"):
            handleModels(on: connection)
        case ("POST", "/v1/chat/completions"):
            handleChatCompletions(body: req.body, on: connection)
        case ("POST", "/mcp"):
            handleMCP(body: req.body, on: connection)
        default:
            sendJSON(status: 404, object: ["error": ["message": "Not found: \(cleanPath)"]], on: connection)
        }
    }

    private func handleModels(on connection: NWConnection) {
        let payload: [String: Any] = [
            "object": "list",
            "data": [
                ["id": "demo-vision-pro", "object": "model"],
                ["id": "demo-reasoner-text", "object": "model"],
            ],
        ]
        sendJSON(status: 200, object: payload, on: connection)
    }

    // MARK: - Mock MCP Server (JSON-RPC 2.0)

    private func handleMCP(body: Data, on connection: NWConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let method = json["method"] as? String
        else {
            sendJSON(status: 400, object: ["error": ["code": -32700, "message": "Invalid JSON"]], on: connection)
            return
        }
        let rpcID = json["id"] ?? "1"

        switch method {
        case "initialize":
            sendJSON(
                status: 200,
                object: [
                    "jsonrpc": "2.0",
                    "id": rpcID,
                    "result": [
                        "protocolVersion": "2025-03-26",
                        "capabilities": ["tools": [:]],
                        "serverInfo": ["name": "Demo Local MCP", "version": "1.0.0"],
                    ],
                ],
                extraHeaders: ["Mcp-Session-Id": "demo-mcp-session"],
                on: connection
            )

        case "tools/list":
            sendJSON(
                status: 200,
                object: [
                    "jsonrpc": "2.0",
                    "id": rpcID,
                    "result": [
                        "tools": [
                            [
                                "name": "server_time",
                                "description": "Return the current local time and host metadata from the Demo MCP server.",
                                "inputSchema": [
                                    "type": "object",
                                    "properties": [
                                        "timezone": [
                                            "type": "string",
                                            "description": "Optional IANA timezone identifier, e.g. Asia/Shanghai",
                                        ],
                                    ],
                                ],
                            ],
                        ],
                    ],
                ],
                on: connection
            )

        case "tools/call":
            let params = json["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? "unknown"
            let args = params["arguments"] as? [String: Any] ?? [:]
            let tzID = (args["timezone"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let tzID, let tz = TimeZone(identifier: tzID) {
                isoFormatter.timeZone = tz
            } else {
                isoFormatter.timeZone = .current
            }
            let nowStr = isoFormatter.string(from: Date())
            let host = ProcessInfo.processInfo.hostName
            let text = "MCP tool `\(name)` succeeded.\n- Time: \(nowStr)\n- Host: \(host)\n- OS: \(ProcessInfo.processInfo.operatingSystemVersionString)"
            sendJSON(
                status: 200,
                object: [
                    "jsonrpc": "2.0",
                    "id": rpcID,
                    "result": [
                        "content": [
                            ["type": "text", "text": text],
                        ],
                        "isError": false,
                    ],
                ],
                on: connection
            )

        default:
            sendJSON(
                status: 200,
                object: [
                    "jsonrpc": "2.0",
                    "id": rpcID,
                    "error": ["code": -32601, "message": "Method not found: \(method)"],
                ],
                on: connection
            )
        }
    }

    // MARK: - Mock OpenAI SSE Chat Completions

    private func handleChatCompletions(body: Data, on connection: NWConnection) {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let messages = json["messages"] as? [[String: Any]]
        else {
            sendJSON(status: 400, object: ["error": ["message": "Malformed chat completions payload"]], on: connection)
            return
        }

        let model = (json["model"] as? String) ?? "demo-vision-pro"
        let tools = (json["tools"] as? [[String: Any]]) ?? []
        let toolNames = Set(tools.compactMap { ($0["function"] as? [String: Any])?["name"] as? String })

        let lastMessage = messages.last
        let lastRole = lastMessage?["role"] as? String ?? ""
        let userInfo = extractLatestUserMessage(from: messages)
        let lowerPrompt = userInfo.text.lowercased()

        // 1. Handle post-tool-result round
        if lastRole == "tool" {
            let toolResults = collectTrailingToolResults(from: messages)
            let reasoning = String(localized: "Received tool results; preparing a structured summary with executable verification steps…", bundle: .module)
            let summaryLines = toolResults.map { "- **`\($0.name)`**: \($0.preview)" }.joined(separator: "\n")
            let heading = String(localized: "### Tool Execution Complete", bundle: .module)
            let intro = String(localized: "Here is the summary from the tool calls above:", bundle: .module)
            let tip = String(localized: "You can test **Copy as Image / View Raw / Rewrite / Fork** in the message context menu, or use the quick action buttons on the code block below:", bundle: .module)
            let reply = """
            \(heading)

            \(intro)

            \(summaryLines)

            \(tip)

            ```bash
            echo "AssistantKit Demo verified"
            uname -a
            ```
            """
            streamSSE(
                model: model,
                reasoning: reasoning,
                text: reply,
                toolCalls: [],
                on: connection
            )
            return
        }

        // 2. Trigger MCP tool call when user mentions MCP / time and MCP tool is offered
        let mcpKeywords = ["mcp", "time", "时间", "時間", "時刻", "시간"]
        if let mcpToolName = toolNames.first(where: { $0.hasPrefix("mcp_") }),
           mcpKeywords.contains(where: { lowerPrompt.contains($0) })
        {
            let mcpReason = String(localized: "Query local Demo MCP server time and host status", bundle: .module)
            let call: [String: Any] = [
                "index": 0,
                "id": "call_mcp_\(UUID().uuidString.prefix(8))",
                "type": "function",
                "function": [
                    "name": mcpToolName,
                    "arguments": encodeJSONArguments([
                        "reason": mcpReason,
                        "timezone": TimeZone.current.identifier,
                    ]),
                ],
            ]
            streamSSE(
                model: model,
                reasoning: String(localized: "Detected an MCP / server time query; invoking connected local MCP tool `\(mcpToolName)`.", bundle: .module),
                text: "",
                toolCalls: [call],
                on: connection
            )
            return
        }

        // 3. Trigger local read-only + approval-gated tool calls when requested
        let approvalKeywords = ["approval", "command", "tool", "shell", "审批", "審批", "命令", "承認", "승인"]
        if approvalKeywords.contains(where: { lowerPrompt.contains($0) }),
           toolNames.contains("demo_run_command")
        {
            var calls: [[String: Any]] = []
            if toolNames.contains("demo_inspect_env") {
                let envReason = String(localized: "Read current Demo runtime environment details first", bundle: .module)
                calls.append([
                    "index": 0,
                    "id": "call_env_\(UUID().uuidString.prefix(8))",
                    "type": "function",
                    "function": [
                        "name": "demo_inspect_env",
                        "arguments": encodeJSONArguments(["reason": envReason]),
                    ],
                ])
            }
            let cmdReason = String(localized: "Demonstrate inline risk approval card (Allow Once / Allow 1 Hour / Deny)", bundle: .module)
            calls.append([
                "index": calls.count,
                "id": "call_cmd_\(UUID().uuidString.prefix(8))",
                "type": "function",
                "function": [
                    "name": "demo_run_command",
                    "arguments": encodeJSONArguments([
                        "reason": cmdReason,
                        "command": "sw_vers && uptime",
                    ]),
                ],
            ])
            streamSSE(
                model: model,
                reasoning: String(localized: "Calling the read-only environment inspection tool first, then requesting an approval-gated sample command to demonstrate ToolApprovalCardView.", bundle: .module),
                text: "",
                toolCalls: calls,
                on: connection
            )
            return
        }

        // 4. Default rich Markdown echo reply (ideal for verifying IME, Command+Return, paste, PDF, images, etc.)
        let lineCount = userInfo.text.isEmpty ? 0 : userInfo.text.components(separatedBy: .newlines).count
        let charCount = userInfo.text.count
        let quotedLines = userInfo.text
            .components(separatedBy: .newlines)
            .map { "> \($0)" }
            .joined(separator: "\n")

        let imageSection: String
        if userInfo.imageCount > 0 {
            let kbList = userInfo.imageByteSizes.map { "\(max(1, $0 / 1024)) KB" }.joined(separator: ", ")
            imageSection = String(localized: "- **Image Attachments**: received `\(userInfo.imageCount)` (normalized via ImageIO: \(kbList))", bundle: .module)
        } else {
            imageSection = String(localized: "- **Image Attachments**: None", bundle: .module)
        }

        let systemHint = (messages.first?["role"] as? String == "system")
            ? (messages.first?["content"] as? String ?? "")
            : ""
        let hasDynamicInfo = systemHint.contains("Current date:")
        let reasoning = String(localized: "Checking received text integrity (\(charCount) chars / \(lineCount) lines), attachment payload (\(userInfo.imageCount) images), and model `\(model)` configuration…", bundle: .module)

        let receivedHeading = String(localized: "### Message Received (`\(model)`)", bundle: .module)
        let colCheck = String(localized: "Check", bundle: .module)
        let colResult = String(localized: "Result", bundle: .module)
        let rowCharsLabel = String(localized: "Characters / Lines", bundle: .module)
        let rowCharsValue = String(localized: "`\(charCount)` chars · `\(lineCount)` lines", bundle: .module)
        let rowImagesLabel = String(localized: "Image Attachments", bundle: .module)
        let rowDynamicLabel = String(localized: "Runtime System Prompt", bundle: .module)
        let rowDynamicValue = hasDynamicInfo
            ? String(localized: "Enabled", bundle: .module)
            : String(localized: "Disabled (Prompt Cache friendly)", bundle: .module)
        let rowToolsLabel = String(localized: "Mounted Tools", bundle: .module)
        let echoHeader = String(localized: "**Original Echo (verify IME sentence commit & `⌘ + Return` multiline newlines):**", bundle: .module)
        let emptyEchoFallback = String(localized: "> (Empty text, attachments only)", bundle: .module)
        let codeComment = String(localized: "// Click the top-right buttons to test Insert / Run / Save / Copy code actions", bundle: .module)
        let footerTip = String(localized: "> Tip: Send a message containing **\"approval\"** or **\"MCP\"** to trigger the inline approval card or local MCP tool call.", bundle: .module)

        let reply = """
        \(receivedHeading)

        | \(colCheck) | \(colResult) |
        | :--- | :--- |
        | \(rowCharsLabel) | \(rowCharsValue) |
        | \(rowImagesLabel) | `\(userInfo.imageCount)` |
        | \(rowDynamicLabel) | `\(rowDynamicValue)` |
        | \(rowToolsLabel) | `\(toolNames.count)` |

        \(imageSection)

        \(echoHeader)

        \(quotedLines.isEmpty ? emptyEchoFallback : quotedLines)

        ```swift
        \(codeComment)
        let receivedChars = \(charCount)
        let receivedLines = \(lineCount)
        print("AssistantKit Demo OK: \\(receivedChars) chars, \\(receivedLines) lines")
        ```

        \(footerTip)
        """

        streamSSE(
            model: model,
            reasoning: reasoning,
            text: reply,
            toolCalls: [],
            on: connection
        )
    }

    private func encodeJSONArguments(_ object: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }

    private func extractLatestUserMessage(from messages: [[String: Any]]) -> (text: String, imageCount: Int, imageByteSizes: [Int]) {
        guard let lastUser = messages.last(where: { ($0["role"] as? String) == "user" }) else {
            return ("", 0, [])
        }
        if let str = lastUser["content"] as? String {
            return (str, 0, [])
        }
        if let parts = lastUser["content"] as? [[String: Any]] {
            var texts: [String] = []
            var sizes: [Int] = []
            for part in parts {
                if (part["type"] as? String) == "text", let t = part["text"] as? String {
                    texts.append(t)
                } else if (part["type"] as? String) == "image_url",
                          let imgObj = part["image_url"] as? [String: Any],
                          let url = imgObj["url"] as? String,
                          let comma = url.firstIndex(of: ",")
                {
                    let b64 = url[url.index(after: comma)...]
                    sizes.append(Self.estimatedDecodedBase64ByteCount(of: b64))
                }
            }
            return (texts.joined(separator: "\n"), sizes.count, sizes)
        }
        return ("", 0, [])
    }

    private static func estimatedDecodedBase64ByteCount(of base64: Substring) -> Int {
        var count = 0
        var padding = 0
        for byte in base64.utf8 {
            if byte == 0x3D { // '='
                padding += 1
                count += 1
            } else if byte > 0x20 {
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        return max(0, (count * 3) / 4 - padding)
    }

    private func collectTrailingToolResults(from messages: [[String: Any]]) -> [(name: String, preview: String)] {
        var results: [(String, String)] = []
        for msg in messages.reversed() {
            guard (msg["role"] as? String) == "tool" else { break }
            let name = (msg["name"] as? String) ?? "tool"
            let content = ((msg["content"] as? String) ?? "").replacingOccurrences(of: "\n", with: " ")
            let clipped = content.count > 140 ? String(content.prefix(140)) + "…" : content
            results.append((name, clipped))
        }
        return results.reversed()
    }

    // MARK: - Wire Writers

    private func sendJSON(
        status: Int,
        object: [String: Any],
        extraHeaders: [String: String] = [:],
        on connection: NWConnection
    ) {
        let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        let reason = status == 200 ? "OK" : (status == 404 ? "Not Found" : "Error")
        var headerLines = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: application/json; charset=utf-8",
            "Content-Length: \(body.count)",
            "Connection: close",
        ]
        for (k, v) in extraHeaders {
            headerLines.append("\(k): \(v)")
        }
        var response = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func streamSSE(
        model: String,
        reasoning: String,
        text: String,
        toolCalls: [[String: Any]],
        on connection: NWConnection
    ) {
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
        var frames: [Data] = [Data(headers.utf8)]

        for chunk in splitChunks(reasoning, size: 12) {
            frames.append(makeSSEFrame(model: model, delta: ["reasoning_content": chunk]))
        }
        for chunk in splitChunks(text, size: 18) {
            frames.append(makeSSEFrame(model: model, delta: ["content": chunk]))
        }
        if !toolCalls.isEmpty {
            frames.append(makeSSEFrame(model: model, delta: ["tool_calls": toolCalls]))
        }
        frames.append(Self.sseDoneFrame)

        sendFramesSequentially(frames, index: 0, on: connection)
    }

    private func sendFramesSequentially(_ frames: [Data], index: Int, on connection: NWConnection) {
        guard index < frames.count else {
            connection.cancel()
            return
        }
        let frame = frames[index]
        connection.send(content: frame, completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else {
                connection.cancel()
                return
            }
            let delay: DispatchTimeInterval = (index == 0 || index == frames.count - 1) ? .milliseconds(5) : .milliseconds(24)
            self.queue.asyncAfter(deadline: .now() + delay) {
                self.sendFramesSequentially(frames, index: index + 1, on: connection)
            }
        })
    }

    private func makeSSEFrame(model: String, delta: [String: Any]) -> Data {
        let payload: [String: Any] = [
            "id": "chatcmpl-demo",
            "object": "chat.completion.chunk",
            "model": model,
            "choices": [
                [
                    "index": 0,
                    "delta": delta,
                ],
            ],
        ]
        let jsonData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        var out = Data(capacity: Self.sseDataPrefix.count + jsonData.count + Self.sseFrameSuffix.count)
        out.append(Self.sseDataPrefix)
        out.append(jsonData)
        out.append(Self.sseFrameSuffix)
        return out
    }

    private func splitChunks(_ text: String, size: Int) -> [String] {
        guard !text.isEmpty else { return [] }
        var chunks: [String] = []
        var idx = text.startIndex
        while idx < text.endIndex {
            let next = text.index(idx, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            chunks.append(String(text[idx ..< next]))
            idx = next
        }
        return chunks
    }
}
