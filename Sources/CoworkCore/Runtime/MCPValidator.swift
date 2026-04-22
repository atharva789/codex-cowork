import Foundation

public struct MCPServerConfiguration: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var transport: String
    public var authSummary: String?
    public var enabled: Bool
    public var command: String?
    public var arguments: [String]
    public var environment: [String: String]
    public var workingDirectory: String?
    public var url: String?

    public init(
        name: String,
        transport: String,
        authSummary: String? = nil,
        enabled: Bool = true,
        command: String? = nil,
        arguments: [String] = [],
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        url: String? = nil
    ) {
        self.name = name
        self.transport = transport
        self.authSummary = authSummary
        self.enabled = enabled
        self.command = command
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.url = url
    }
}

public enum MCPValidationStatus: String, Codable, Sendable, Equatable {
    case healthy
    case warning
    case failed
    case unsupported
}

public struct MCPServerValidationResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var transport: String
    public var status: MCPValidationStatus
    public var summary: String
    public var detail: String
    public var toolCount: Int
    public var promptCount: Int
    public var resourceCount: Int
    public var serverName: String?
    public var serverVersion: String?
    public var checkedAt: Date

    public init(
        name: String,
        transport: String,
        status: MCPValidationStatus,
        summary: String,
        detail: String,
        toolCount: Int = 0,
        promptCount: Int = 0,
        resourceCount: Int = 0,
        serverName: String? = nil,
        serverVersion: String? = nil,
        checkedAt: Date = Date()
    ) {
        self.name = name
        self.transport = transport
        self.status = status
        self.summary = summary
        self.detail = detail
        self.toolCount = toolCount
        self.promptCount = promptCount
        self.resourceCount = resourceCount
        self.serverName = serverName
        self.serverVersion = serverVersion
        self.checkedAt = checkedAt
    }
}

public actor MCPValidator {
    private let clientName: String
    private let clientVersion: String

    public init(clientName: String = "Codex Cowork", clientVersion: String = "1.0") {
        self.clientName = clientName
        self.clientVersion = clientVersion
    }

    public func validateAll(_ servers: [MCPServerConfiguration]) async -> [MCPServerValidationResult] {
        var results: [MCPServerValidationResult] = []
        for server in servers.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            results.append(await validate(server))
        }
        return results
    }

    public func validate(_ server: MCPServerConfiguration) async -> MCPServerValidationResult {
        guard server.enabled else {
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .warning,
                summary: "Server is configured but disabled.",
                detail: "Enable this server in Codex before validating it."
            )
        }

        switch server.transport.lowercased() {
        case "stdio":
            return await validateStdio(server)
        case "streamable_http", "http", "https":
            return await validateHTTP(server)
        default:
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .unsupported,
                summary: "Transport is not supported by the validator yet.",
                detail: "This validator currently supports stdio and streamable HTTP MCP servers."
            )
        }
    }
}

private extension MCPValidator {
    enum ValidationError: LocalizedError {
        case invalidConfiguration(String)
        case timedOut(String)
        case noResponse(String)
        case serverError(String)
        case malformedResponse(String)

        var errorDescription: String? {
            switch self {
            case let .invalidConfiguration(message),
                 let .timedOut(message),
                 let .noResponse(message),
                 let .serverError(message),
                 let .malformedResponse(message):
                return message
            }
        }
    }

    struct CapabilitySnapshot {
        var serverName: String?
        var serverVersion: String?
        var advertisesTools: Bool
        var advertisesPrompts: Bool
        var advertisesResources: Bool
    }

    func validateStdio(_ server: MCPServerConfiguration) async -> MCPServerValidationResult {
        let checkedAt = Date()

        guard let command = server.command, command.isEmpty == false else {
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .failed,
                summary: "Missing launch command.",
                detail: "Codex did not provide a runnable stdio command for this server.",
                checkedAt: checkedAt
            )
        }

        let process = Process()
        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()

        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.arguments = server.arguments
        if let workingDirectory = server.workingDirectory, workingDirectory.isEmpty == false {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }

        var environment = ProcessInfo.processInfo.environment
        for (key, value) in server.environment {
            environment[key] = value
        }
        process.environment = environment

        var buffer = Data()

        do {
            process.executableURL = URL(
                fileURLWithPath: try resolveExecutablePath(
                    command,
                    workingDirectory: server.workingDirectory,
                    environment: environment
                )
            )
            try process.run()

            try write(
                rpcRequest(
                    id: 1,
                    method: "initialize",
                    params: [
                        "protocolVersion": "2025-03-26",
                        "capabilities": [:],
                        "clientInfo": [
                            "name": clientName,
                            "version": clientVersion,
                        ],
                    ]
                ),
                to: stdinPipe.fileHandleForWriting
            )

            let initializeResponse = try await nextResponse(
                matchingID: 1,
                from: stdoutPipe.fileHandleForReading,
                buffer: &buffer,
                timeout: 6
            )
            let capabilities = try capabilitySnapshot(from: initializeResponse)

            try write(
                rpcNotification(method: "notifications/initialized"),
                to: stdinPipe.fileHandleForWriting
            )

            let toolCount = try await probeListCount(
                ifAdvertised: capabilities.advertisesTools,
                requestID: 2,
                method: "tools/list",
                resultKey: "tools",
                stdin: stdinPipe.fileHandleForWriting,
                stdout: stdoutPipe.fileHandleForReading,
                buffer: &buffer
            )
            let promptCount = try await probeListCount(
                ifAdvertised: capabilities.advertisesPrompts,
                requestID: 3,
                method: "prompts/list",
                resultKey: "prompts",
                stdin: stdinPipe.fileHandleForWriting,
                stdout: stdoutPipe.fileHandleForReading,
                buffer: &buffer
            )
            let resourceCount = try await probeListCount(
                ifAdvertised: capabilities.advertisesResources,
                requestID: 4,
                method: "resources/list",
                resultKey: "resources",
                stdin: stdinPipe.fileHandleForWriting,
                stdout: stdoutPipe.fileHandleForReading,
                buffer: &buffer
            )

            process.terminate()

            let detail = [
                capabilities.serverName.map { "Server: \($0)\(capabilities.serverVersion.map { " \($0)" } ?? "")" },
                "Tools: \(toolCount)",
                "Prompts: \(promptCount)",
                "Resources: \(resourceCount)",
                server.authSummary.map { "Auth: \($0)" },
            ]
            .compactMap { $0 }
            .joined(separator: "\n")

            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .healthy,
                summary: "Connected successfully over stdio.",
                detail: detail,
                toolCount: toolCount,
                promptCount: promptCount,
                resourceCount: resourceCount,
                serverName: capabilities.serverName,
                serverVersion: capabilities.serverVersion,
                checkedAt: checkedAt
            )
        } catch {
            if process.isRunning {
                process.terminate()
            }
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .failed,
                summary: "Could not complete the stdio MCP handshake.",
                detail: error.localizedDescription,
                checkedAt: checkedAt
            )
        }
    }

    func validateHTTP(_ server: MCPServerConfiguration) async -> MCPServerValidationResult {
        let checkedAt = Date()

        guard let urlString = server.url, let url = URL(string: urlString) else {
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .failed,
                summary: "Missing MCP endpoint URL.",
                detail: "Codex did not provide a usable URL for this HTTP MCP server.",
                checkedAt: checkedAt
            )
        }

        do {
            let initializeResponse = try await sendHTTPRequest(
                url: url,
                body: rpcRequest(
                    id: 1,
                    method: "initialize",
                    params: [
                        "protocolVersion": "2025-03-26",
                        "capabilities": [:],
                        "clientInfo": [
                            "name": clientName,
                            "version": clientVersion,
                        ],
                    ]
                ),
                sessionID: nil
            )

            let capabilities = try capabilitySnapshot(from: initializeResponse.object)
            let sessionID = initializeResponse.sessionID

            _ = try? await sendHTTPRequest(
                url: url,
                body: rpcNotification(method: "notifications/initialized"),
                sessionID: sessionID
            )

            let toolCount = try await probeHTTPListCount(
                ifAdvertised: capabilities.advertisesTools,
                url: url,
                sessionID: sessionID,
                requestID: 2,
                method: "tools/list",
                resultKey: "tools"
            )
            let promptCount = try await probeHTTPListCount(
                ifAdvertised: capabilities.advertisesPrompts,
                url: url,
                sessionID: sessionID,
                requestID: 3,
                method: "prompts/list",
                resultKey: "prompts"
            )
            let resourceCount = try await probeHTTPListCount(
                ifAdvertised: capabilities.advertisesResources,
                url: url,
                sessionID: sessionID,
                requestID: 4,
                method: "resources/list",
                resultKey: "resources"
            )

            let detail = [
                capabilities.serverName.map { "Server: \($0)\(capabilities.serverVersion.map { " \($0)" } ?? "")" },
                "Endpoint: \(url.absoluteString)",
                "Tools: \(toolCount)",
                "Prompts: \(promptCount)",
                "Resources: \(resourceCount)",
                server.authSummary.map { "Auth: \($0)" },
                sessionID.map { "Session: \($0)" },
            ]
            .compactMap { $0 }
            .joined(separator: "\n")

            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .healthy,
                summary: "Connected successfully over HTTP.",
                detail: detail,
                toolCount: toolCount,
                promptCount: promptCount,
                resourceCount: resourceCount,
                serverName: capabilities.serverName,
                serverVersion: capabilities.serverVersion,
                checkedAt: checkedAt
            )
        } catch {
            return MCPServerValidationResult(
                name: server.name,
                transport: server.transport,
                status: .warning,
                summary: "HTTP MCP endpoint needs attention.",
                detail: error.localizedDescription,
                checkedAt: checkedAt
            )
        }
    }

    func capabilitySnapshot(from responseObject: [String: Any]) throws -> CapabilitySnapshot {
        if let error = responseObject["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "The MCP server returned an error."
            throw ValidationError.serverError(message)
        }

        guard let result = responseObject["result"] as? [String: Any] else {
            throw ValidationError.malformedResponse("The MCP server did not return a valid initialize result.")
        }

        let serverInfo = result["serverInfo"] as? [String: Any]
        let capabilities = result["capabilities"] as? [String: Any] ?? [:]

        return CapabilitySnapshot(
            serverName: serverInfo?["name"] as? String,
            serverVersion: serverInfo?["version"] as? String,
            advertisesTools: capabilities["tools"] != nil,
            advertisesPrompts: capabilities["prompts"] != nil,
            advertisesResources: capabilities["resources"] != nil
        )
    }

    func probeListCount(
        ifAdvertised isAdvertised: Bool,
        requestID: Int,
        method: String,
        resultKey: String,
        stdin: FileHandle,
        stdout: FileHandle,
        buffer: inout Data
    ) async throws -> Int {
        guard isAdvertised else {
            return 0
        }

        try write(
            rpcRequest(id: requestID, method: method, params: [:]),
            to: stdin
        )
        let response = try await nextResponse(
            matchingID: requestID,
            from: stdout,
            buffer: &buffer,
            timeout: 6
        )

        if let error = response["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "\(method) failed."
            throw ValidationError.serverError(message)
        }

        guard
            let result = response["result"] as? [String: Any],
            let list = result[resultKey] as? [[String: Any]]
        else {
            return 0
        }
        return list.count
    }

    func probeHTTPListCount(
        ifAdvertised isAdvertised: Bool,
        url: URL,
        sessionID: String?,
        requestID: Int,
        method: String,
        resultKey: String
    ) async throws -> Int {
        guard isAdvertised else {
            return 0
        }

        let response = try await sendHTTPRequest(
            url: url,
            body: rpcRequest(id: requestID, method: method, params: [:]),
            sessionID: sessionID
        )
        if let error = response.object["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "\(method) failed."
            throw ValidationError.serverError(message)
        }
        guard
            let result = response.object["result"] as? [String: Any],
            let list = result[resultKey] as? [[String: Any]]
        else {
            return 0
        }
        return list.count
    }

    func rpcRequest(id: Int, method: String, params: [String: Any]) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params,
        ]
    }

    func rpcNotification(method: String) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "method": method,
        ]
    }

    func write(_ object: [String: Any], to handle: FileHandle) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        var payload = data
        payload.append(0x0A)
        try handle.write(contentsOf: payload)
    }

    func nextResponse(
        matchingID: Int,
        from handle: FileHandle,
        buffer: inout Data,
        timeout: TimeInterval
    ) async throws -> [String: Any] {
        while true {
            let object = try await nextJSONObject(from: handle, buffer: &buffer, timeout: timeout)
            if let id = object["id"] as? Int, id == matchingID {
                return object
            }
        }
    }

    func nextJSONObject(
        from handle: FileHandle,
        buffer: inout Data,
        timeout: TimeInterval
    ) async throws -> [String: Any] {
        while true {
            if let newlineIndex = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer[..<newlineIndex]
                buffer.removeSubrange(...newlineIndex)
                let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty {
                    continue
                }
                guard let data = line.data(using: .utf8),
                      let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                return object
            }

            let chunk = try await readChunk(from: handle, timeout: timeout)
            if chunk.isEmpty {
                throw ValidationError.noResponse("The MCP server closed its output stream before replying.")
            }
            buffer.append(chunk)
        }
    }

    func readChunk(from handle: FileHandle, timeout: TimeInterval) async throws -> Data {
        try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        continuation.resume(returning: handle.availableData)
                    }
                }
            }

            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                throw ValidationError.timedOut("Timed out while waiting for the MCP server to respond.")
            }

            let data = try await group.next() ?? Data()
            group.cancelAll()
            return data
        }
    }

    func sendHTTPRequest(
        url: URL,
        body: [String: Any],
        sessionID: String?
    ) async throws -> (object: [String: Any], sessionID: String?) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if let sessionID, sessionID.isEmpty == false {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 8
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ValidationError.malformedResponse("The MCP endpoint did not return an HTTP response.")
        }

        let responseBody = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw ValidationError.serverError("The MCP endpoint rejected validation with HTTP \(httpResponse.statusCode). Configure auth before using this server.")
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw ValidationError.serverError(
                responseBody.isEmpty
                ? "The MCP endpoint returned HTTP \(httpResponse.statusCode)."
                : "The MCP endpoint returned HTTP \(httpResponse.statusCode): \(responseBody)"
            )
        }

        guard
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw ValidationError.malformedResponse("The MCP endpoint returned a non-JSON response.")
        }

        let sessionID = httpResponse.value(forHTTPHeaderField: "Mcp-Session-Id")
            ?? httpResponse.value(forHTTPHeaderField: "MCP-Session-Id")

        return (object: object, sessionID: sessionID)
    }

    func resolveExecutablePath(
        _ command: String,
        workingDirectory: String?,
        environment: [String: String]
    ) throws -> String {
        if command.hasPrefix("/") {
            return command
        }

        let fileManager = FileManager.default

        if command.contains("/") {
            let baseURL: URL
            if let workingDirectory, workingDirectory.isEmpty == false {
                baseURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
            } else {
                baseURL = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
            }
            let resolved = baseURL.appendingPathComponent(command).standardizedFileURL.path
            if fileManager.isExecutableFile(atPath: resolved) {
                return resolved
            }
        }

        let path = environment["PATH"] ?? ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        for directory in path.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory), isDirectory: true)
                .appendingPathComponent(command)
                .path
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        throw ValidationError.invalidConfiguration("Could not resolve executable \(command) on this Mac.")
    }
}
