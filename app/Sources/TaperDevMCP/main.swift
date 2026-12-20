import Foundation

@available(macOS 14.2, *)
func writeResponse(_ response: JSONRPCResponse) {
    let encoder = JSONEncoder()
    guard let data = try? encoder.encode(response),
          let line = String(data: data, encoding: .utf8) else { return }
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

guard #available(macOS 14.2, *) else {
    fputs("taper-mcp requires macOS 14.2+\n", stderr)
    exit(1)
}

let controller = await MainActor.run { TaperMCPController() }

while let line = readLine(strippingNewline: true) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { continue }

    guard let data = trimmed.data(using: .utf8),
          let req = try? JSONDecoder().decode(JSONRPCRequest.self, from: data) else {
        writeResponse(JSONRPCResponse(
            id: .null,
            result: nil,
            error: JSONRPCError(code: -32700, message: "Parse error")
        ))
        continue
    }

    // Notifications (no id) do not receive responses
    guard let reqID = req.id else { continue }

    switch req.method {
    case "initialize":
        let result: JSONValue = .object([
            "protocolVersion": .string("2024-11-05"),
            "capabilities": .object(["tools": .object([:])]),
            "serverInfo": .object([
                "name": .string("taper-dev"),
                "version": .string("1.0.0")
            ])
        ])
        writeResponse(JSONRPCResponse(id: reqID, result: result, error: nil))

    case "ping":
        writeResponse(JSONRPCResponse(id: reqID, result: .object([:]), error: nil))

    case "tools/list":
        let tools = await MainActor.run { controller.toolDefinitions() }
        writeResponse(JSONRPCResponse(id: reqID, result: .object(["tools": .array(tools)]), error: nil))

    case "tools/call":
        let paramsObj = req.params?.objectValue ?? [:]
        guard let toolName = paramsObj["name"]?.stringValue else {
            writeResponse(JSONRPCResponse(
                id: reqID,
                result: nil,
                error: JSONRPCError(code: -32602, message: "Missing tool name")
            ))
            continue
        }
        let toolArgs = paramsObj["arguments"]?.objectValue ?? [:]
        let (isError, text) = await controller.handleToolCall(name: toolName, args: toolArgs)
        let result: JSONValue = .object([
            "isError": .bool(isError),
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(text)
                ])
            ])
        ])
        writeResponse(JSONRPCResponse(id: reqID, result: result, error: nil))

    default:
        writeResponse(JSONRPCResponse(
            id: reqID,
            result: nil,
            error: JSONRPCError(code: -32601, message: "Method not found: \(req.method)")
        ))
    }
}

await MainActor.run { controller.shutdown() }
