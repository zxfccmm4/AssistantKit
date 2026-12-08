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

final class MockLocalServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.assistantkit.demo.mockserver")
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    var baseURLString: String {
        "http://127.0.0.1:\(port)/v1"
    }

    var mcpEndpointString: String {
        "http://127.0.0.1:\(port)/mcp"
    }

    func start() throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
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
        readySem.wait()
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

            if let parsed = self.tryParseHTTPRequest(from: accumulated) {
                self.route(parsed, on: connection)
                return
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

    private func tryParseHTTPRequest(from data: Data) -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEndRange = data.range(of: separator) else { return nil }
        let headerData = data[..<headerEndRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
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

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerEndRange.upperBound
        let availableBodyCount = data.count - bodyStart
        guard availableBodyCount >= contentLength else { return nil }

        let body = Data(data[bodyStart ..< (bodyStart + contentLength)])
        return HTTPRequest(method: method, path: path, headers: headers, body: body)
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
            let formatter = ISO8601DateFormatter()
            if let tzID, let tz = TimeZone(identifier: tzID) {
                formatter.timeZone = tz
            } else {
                formatter.timeZone = .current
            }
            let nowStr = formatter.string(from: Date())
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
            let reasoning = "已拿到工具返回结果，正在整理结构化摘要并附上可执行验证步骤…"
            let summaryLines = toolResults.map { "- **`\($0.name)`**: \($0.preview)" }.joined(separator: "\n")
            let reply = """
            ### 工具执行完成

            以下是刚才工具调用的返回摘要：

            \(summaryLines)

            你可以继续测试右键回复菜单的 **复制为图片 / View Raw / Rewrite / Fork**，或使用下方代码块的快捷按钮：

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
        if let mcpToolName = toolNames.first(where: { $0.hasPrefix("mcp_") }),
           (lowerPrompt.contains("mcp") || lowerPrompt.contains("时间") || lowerPrompt.contains("time"))
        {
            let call: [String: Any] = [
                "index": 0,
                "id": "call_mcp_\(UUID().uuidString.prefix(8))",
                "type": "function",
                "function": [
                    "name": mcpToolName,
                    "arguments": #"{"reason":"查询本地 Demo MCP 服务器时间与主机状态","timezone":"Asia/Shanghai"}"#,
                ],
            ]
            streamSSE(
                model: model,
                reasoning: "检测到你询问 MCP / 服务器时间，准备调用已连接的本地 MCP 工具 `\(mcpToolName)`。",
                text: "",
                toolCalls: [call],
                on: connection
            )
            return
        }

        // 3. Trigger local read-only + approval-gated tool calls when requested
        if (lowerPrompt.contains("审批") || lowerPrompt.contains("approval") || lowerPrompt.contains("命令") || lowerPrompt.contains("tool") || lowerPrompt.contains("shell")),
           toolNames.contains("demo_run_command")
        {
            var calls: [[String: Any]] = []
            if toolNames.contains("demo_inspect_env") {
                calls.append([
                    "index": 0,
                    "id": "call_env_\(UUID().uuidString.prefix(8))",
                    "type": "function",
                    "function": [
                        "name": "demo_inspect_env",
                        "arguments": #"{"reason":"先读取当前 Demo 运行环境信息"}"#,
                    ],
                ])
            }
            calls.append([
                "index": calls.count,
                "id": "call_cmd_\(UUID().uuidString.prefix(8))",
                "type": "function",
                "function": [
                    "name": "demo_run_command",
                    "arguments": #"{"reason":"演示内联风险审批卡片（Allow Once / Allow 1 Hour / Deny）","command":"sw_vers && uptime"}"#,
                ],
            ])
            streamSSE(
                model: model,
                reasoning: "先调用只读环境检测工具，再请求执行一条带审批门槛的示例命令以演示 ToolApprovalCardView。",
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
            imageSection = "- **图片附件**：收到 `\(userInfo.imageCount)` 张（经 ImageIO 标准化后大小：\(kbList)）"
        } else {
            imageSection = "- **图片附件**：无"
        }

        let systemHint = (messages.first?["role"] as? String == "system")
            ? (messages.first?["content"] as? String ?? "")
            : ""
        let hasDynamicInfo = systemHint.contains("Current date:")
        let reasoning = "正在检查收到的文本完整性（\(charCount) 字符 / \(lineCount) 行）、附件负载（\(userInfo.imageCount) 张图片）以及模型 `\(model)` 配置…"

        let reply = """
        ### 已收到你的消息（`\(model)`）

        | 检查项 | 接收结果 |
        | :--- | :--- |
        | 字符数 / 行数 | `\(charCount)` 字符 · `\(lineCount)` 行 |
        | 图片附件 | `\(userInfo.imageCount)` 张 |
        | 运行时动态系统信息 | `\(hasDynamicInfo ? "开启" : "关闭（Prompt Cache 友好）")` |
        | 已挂载工具数 | `\(toolNames.count)` 个 |

        \(imageSection)

        **原文回显（用于核对中文输入法整句提交与 `⌘ + 回车` 多行换行）：**

        \(quotedLines.isEmpty ? "> (空文本，仅附件)" : quotedLines)

        ```swift
        // 可点击右上角按钮测试 Insert / Run / Save / Copy 代码块操作
        let receivedChars = \(charCount)
        let receivedLines = \(lineCount)
        print("AssistantKit Demo OK: \\(receivedChars) chars, \\(receivedLines) lines")
        ```

        > 提示：发送包含 **「审批」** 或 **「MCP」** 的消息，可以分别触发内联审批卡片和本地 MCP 工具调用。
        """

        streamSSE(
            model: model,
            reasoning: reasoning,
            text: reply,
            toolCalls: [],
            on: connection
        )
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
                    let b64 = String(url[url.index(after: comma)...])
                    sizes.append(Data(base64Encoded: b64)?.count ?? 0)
                }
            }
            return (texts.joined(separator: "\n"), sizes.count, sizes)
        }
        return ("", 0, [])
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
        frames.append(Data("data: [DONE]\n\n".utf8))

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
        var out = Data("data: ".utf8)
        out.append(jsonData)
        out.append(Data("\n\n".utf8))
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
