import AppKit
import CoworkCore
import Foundation

struct CodexAccountSnapshot: Equatable {
    var isInstalled: Bool
    var isLoggedIn: Bool
    var statusLine: String
    var binaryPath: String?
    var defaultModelName: String?

    static let unavailable = CodexAccountSnapshot(
        isInstalled: false,
        isLoggedIn: false,
        statusLine: "Codex CLI not found on this Mac.",
        binaryPath: nil,
        defaultModelName: nil
    )
}

struct CodexMCPServerRecord: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var transport: String
    var endpointSummary: String
    var status: String
    var auth: String
    var enabled: Bool
    var cwd: String?
    var removeCommand: String?
}

struct CodexMarketplaceRecord: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var sourceType: String
    var source: String
    var lastUpdated: String?
}

struct CodexPluginRecord: Identifiable, Hashable {
    var id: String { key }
    var key: String
    var enabled: Bool
}

struct CodexRuntimeSnapshot: Equatable {
    var account: CodexAccountSnapshot
    var mcpServers: [CodexMCPServerRecord]
    var marketplaces: [CodexMarketplaceRecord]
    var plugins: [CodexPluginRecord]
    var warnings: [String]
}

enum CodexMCPDraft {
    case command(
        name: String,
        command: String,
        arguments: [String],
        environment: [String: String]
    )
    case url(
        name: String,
        url: String
    )
}

struct CodexExecutionResult {
    var finalMessage: String
    var transcriptEvents: [String]
    var warnings: [String]
}

enum CodexCLIError: LocalizedError {
    case unavailable
    case invalidDraft(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Codex CLI is not installed or could not be located."
        case let .invalidDraft(message):
            return message
        case let .commandFailed(message):
            return message
        }
    }
}

actor CodexCLI {
    static let shared = CodexCLI()

    private let defaultPATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    private let cachedBinaryPathKey = "CodexCowork.LastKnownCodexBinaryPath"

    func snapshot() -> CodexRuntimeSnapshot {
        let configuration = parseConfiguration()

        guard let binaryPath = try? resolveBinaryPath() else {
            return CodexRuntimeSnapshot(
                account: .unavailable,
                mcpServers: [],
                marketplaces: configuration.marketplaces,
                plugins: configuration.plugins,
                warnings: configuration.warnings
            )
        }

        let account: CodexAccountSnapshot
        if let statusOutput = try? run(arguments: ["login", "status"], binaryPath: binaryPath).stdout {
            account = parseAccount(from: statusOutput, binaryPath: binaryPath, defaultModelName: configuration.defaultModelName)
        } else {
            account = CodexAccountSnapshot(
                isInstalled: true,
                isLoggedIn: false,
                statusLine: "Codex CLI detected. Sign in with ChatGPT to enable runtime execution.",
                binaryPath: binaryPath,
                defaultModelName: configuration.defaultModelName
            )
        }

        let mcpServers = (try? loadMCPServers(binaryPath: binaryPath)) ?? []
        let warnings = configuration.warnings + (mcpServers.isEmpty && account.isInstalled ? [] : [])

        return CodexRuntimeSnapshot(
            account: account,
            mcpServers: mcpServers,
            marketplaces: configuration.marketplaces,
            plugins: configuration.plugins,
            warnings: warnings
        )
    }

    func openLoginInTerminal() throws {
        let binaryPath = try resolveBinaryPath()
        let quotedBinaryPath = binaryPath.replacingOccurrences(of: "\"", with: "\\\"")
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("codex-cowork-login.command")
        let contents = """
        #!/bin/zsh
        clear
        echo "Codex Cowork is opening Codex login."
        echo
        "\(quotedBinaryPath)" login
        echo
        echo "Sign-in flow finished. You can return to Codex Cowork."
        sleep 1
        exit 0
        """
        try contents.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        NSWorkspace.shared.open(scriptURL)
    }

    func openCodexApp() throws {
        do {
            let binaryPath = try resolveBinaryPath()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binaryPath)
            process.arguments = ["app"]
            process.environment = mergedEnvironment()
            try process.run()
        } catch {
            throw error
        }
    }

    func addMarketplace(source: String, ref: String? = nil, sparsePath: String? = nil) throws {
        let binaryPath = try resolveBinaryPath()
        var arguments = ["plugin", "marketplace", "add"]
        if let ref, ref.isEmpty == false {
            arguments += ["--ref", ref]
        }
        if let sparsePath, sparsePath.isEmpty == false {
            arguments += ["--sparse", sparsePath]
        }
        arguments.append(source)
        _ = try run(arguments: arguments, binaryPath: binaryPath)
    }

    func upgradeMarketplace(named marketplaceName: String?) throws {
        let binaryPath = try resolveBinaryPath()
        var arguments = ["plugin", "marketplace", "upgrade"]
        if let marketplaceName, marketplaceName.isEmpty == false {
            arguments.append(marketplaceName)
        }
        _ = try run(arguments: arguments, binaryPath: binaryPath)
    }

    func removeMarketplace(named marketplaceName: String) throws {
        let binaryPath = try resolveBinaryPath()
        _ = try run(arguments: ["plugin", "marketplace", "remove", marketplaceName], binaryPath: binaryPath)
    }

    func addMCPServer(_ draft: CodexMCPDraft) throws {
        let binaryPath = try resolveBinaryPath()
        switch draft {
        case let .command(name, command, arguments, environment):
            guard name.isEmpty == false, command.isEmpty == false else {
                throw CodexCLIError.invalidDraft("Provide both an MCP name and a launch command.")
            }
            var commandArguments = ["mcp", "add", name]
            for (key, value) in environment.sorted(by: { $0.key < $1.key }) where key.isEmpty == false && value.isEmpty == false {
                commandArguments += ["--env", "\(key)=\(value)"]
            }
            commandArguments.append("--")
            commandArguments.append(command)
            commandArguments.append(contentsOf: arguments)
            _ = try run(arguments: commandArguments, binaryPath: binaryPath)
        case let .url(name, url):
            guard name.isEmpty == false, url.isEmpty == false else {
                throw CodexCLIError.invalidDraft("Provide both an MCP name and a URL.")
            }
            _ = try run(arguments: ["mcp", "add", name, "--url", url], binaryPath: binaryPath)
        }
    }

    func removeMCPServer(named name: String) throws {
        let binaryPath = try resolveBinaryPath()
        _ = try run(arguments: ["mcp", "remove", name], binaryPath: binaryPath)
    }

    func mcpServerConfigurations() throws -> [MCPServerConfiguration] {
        let binaryPath = try resolveBinaryPath()
        let configurations = try loadMCPServerConfigurations(binaryPath: binaryPath)
        return configurations.sorted { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func installCompatibleExtension(_ compatibleExtension: CompatibleExtension) throws -> String {
        guard let launchCommand = compatibleExtension.launchCommand, launchCommand.isEmpty == false else {
            throw CodexCLIError.invalidDraft("This imported extension does not expose a launch command yet.")
        }

        let name = sanitizedMCPName(from: compatibleExtension.displayName)
        try addMCPServer(
            .command(
                name: name,
                command: launchCommand,
                arguments: compatibleExtension.launchArguments,
                environment: compatibleExtension.launchEnvironment
            )
        )
        return name
    }

    func executeTask(
        prompt: String,
        modelName: String?,
        workingDirectory: URL?,
        additionalDirectories: [URL],
        includeUserConfig: Bool
    ) throws -> CodexExecutionResult {
        let binaryPath = try resolveBinaryPath()
        var arguments = [
            "exec",
            "--skip-git-repo-check",
            "--ephemeral",
            "--full-auto",
            "--json",
        ]
        if includeUserConfig == false {
            arguments.append("--ignore-user-config")
        }
        if let workingDirectory {
            arguments += ["-C", workingDirectory.path]
        }
        for directory in additionalDirectories {
            arguments += ["--add-dir", directory.path]
        }
        if let modelName = cliModelArgument(for: modelName) {
            arguments += ["-m", modelName]
        }
        arguments.append(prompt)

        let output = try run(arguments: arguments, binaryPath: binaryPath)
        return try parseExecutionResult(from: output)
    }

    private func loadMCPServers(binaryPath: String) throws -> [CodexMCPServerRecord] {
        try loadMCPServerConfigurations(binaryPath: binaryPath).map { configuration in
            CodexMCPServerRecord(
                name: configuration.name,
                transport: configuration.transport,
                endpointSummary: configuration.url ?? configuration.command ?? "Configured",
                status: configuration.enabled ? "enabled" : "disabled",
                auth: configuration.authSummary ?? "Unknown",
                enabled: configuration.enabled,
                cwd: configuration.workingDirectory,
                removeCommand: "codex mcp remove \(configuration.name)"
            )
        }
    }

    private func loadMCPServerConfigurations(binaryPath: String) throws -> [MCPServerConfiguration] {
        let listOutput = try run(arguments: ["mcp", "list"], binaryPath: binaryPath).stdout
        let summaryByName = parseMCPListSummaries(from: listOutput)
        let names = summaryByName.keys.sorted()

        return try names.map { name in
            let details = try run(arguments: ["mcp", "get", name], binaryPath: binaryPath).stdout
            let detailMap = parseKeyValueOutput(details)
            return MCPServerConfiguration(
                name: name,
                transport: detailMap["transport"] ?? "unknown",
                authSummary: summaryByName[name]?.auth ?? "Unknown",
                enabled: (detailMap["enabled"] ?? "true") == "true",
                command: normalizedCLIValue(detailMap["command"]),
                arguments: parsedCLIList(detailMap["args"]),
                environment: parsedCLIEnvironment(detailMap["env"]),
                workingDirectory: normalizedCLIValue(detailMap["cwd"]),
                url: normalizedCLIValue(detailMap["url"])
            )
        }
    }

    private func parseExecutionResult(from output: CommandOutput) throws -> CodexExecutionResult {
        let lines = output.stdout
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var transcriptEvents: [String] = []
        var assistantMessages: [String] = []
        var warnings = output.stderr
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }

        for line in lines {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = object["type"] as? String else {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty == false && trimmed.contains("ERROR") {
                    warnings.append(trimmed)
                }
                continue
            }

            switch type {
            case "thread.started":
                transcriptEvents.append("Codex session started.")
            case "turn.started":
                transcriptEvents.append("Codex turn started.")
            case "turn.completed":
                transcriptEvents.append("Codex turn completed.")
            case "turn.failed":
                let errorMessage = ((object["error"] as? [String: Any])?["message"] as? String) ?? "Codex execution failed."
                throw CodexCLIError.commandFailed(errorMessage)
            case "error":
                let message = object["message"] as? String ?? "Codex execution failed."
                throw CodexCLIError.commandFailed(message)
            case "item.completed":
                if let item = object["item"] as? [String: Any],
                   let itemType = item["type"] as? String,
                   itemType == "agent_message",
                   let text = item["text"] as? String {
                    assistantMessages.append(text)
                    transcriptEvents.append("Assistant produced a response.")
                }
            default:
                continue
            }
        }

        let finalMessage = assistantMessages.last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if finalMessage.isEmpty {
            throw CodexCLIError.commandFailed("Codex execution finished without a final assistant message.")
        }

        return CodexExecutionResult(
            finalMessage: finalMessage,
            transcriptEvents: transcriptEvents,
            warnings: warnings
        )
    }

    private func parseAccount(from output: String, binaryPath: String, defaultModelName: String?) -> CodexAccountSnapshot {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let loggedIn = trimmed.localizedCaseInsensitiveContains("logged in")
        return CodexAccountSnapshot(
            isInstalled: true,
            isLoggedIn: loggedIn,
            statusLine: trimmed.isEmpty ? "Codex CLI detected." : trimmed,
            binaryPath: binaryPath,
            defaultModelName: defaultModelName
        )
    }

    private func parseMCPListSummaries(from output: String) -> [String: (status: String, auth: String)] {
        var summaries: [String: (status: String, auth: String)] = [:]

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard
                line.isEmpty == false,
                line.hasPrefix("WARNING:") == false,
                line.hasPrefix("Name") == false
            else {
                continue
            }

            let components = line.split(whereSeparator: { $0.isWhitespace })
            guard components.count >= 3 else {
                continue
            }

            let name = String(components[0])
            let auth = String(components.last ?? "")
            let status = String(components[components.count - 2])
            summaries[name] = (status: status, auth: auth)
        }

        return summaries
    }

    private func parseConfiguration() -> (marketplaces: [CodexMarketplaceRecord], plugins: [CodexPluginRecord], defaultModelName: String?, warnings: [String]) {
        let configURL = URL(fileURLWithPath: NSString(string: "~/.codex/config.toml").expandingTildeInPath)
        guard let contents = try? String(contentsOf: configURL, encoding: .utf8) else {
            return ([], [], nil, ["Codex config.toml was not readable."])
        }

        enum Section {
            case root
            case marketplace(String)
            case plugin(String)
            case other
        }

        struct MutableMarketplace {
            var sourceType = "unknown"
            var source = ""
            var lastUpdated: String?
        }

        var section: Section = .root
        var marketplaces: [String: MutableMarketplace] = [:]
        var plugins: [String: Bool] = [:]
        var defaultModelName: String?

        for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.isEmpty == false, line.hasPrefix("#") == false else {
                continue
            }

            if line.hasPrefix("[marketplaces.") {
                let name = line
                    .replacingOccurrences(of: "[marketplaces.", with: "")
                    .replacingOccurrences(of: "]", with: "")
                section = .marketplace(name)
                continue
            }
            if line.hasPrefix("[plugins.") {
                let name = line
                    .replacingOccurrences(of: "[plugins.", with: "")
                    .replacingOccurrences(of: "]", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                section = .plugin(name)
                continue
            }
            if line.hasPrefix("[") {
                section = .other
                continue
            }

            switch section {
            case .root:
                if line.hasPrefix("model =") {
                    defaultModelName = quotedValue(from: line)
                }
            case let .marketplace(name):
                var record = marketplaces[name, default: MutableMarketplace()]
                if line.hasPrefix("source_type =") {
                    record.sourceType = quotedValue(from: line) ?? record.sourceType
                } else if line.hasPrefix("source =") {
                    record.source = quotedValue(from: line) ?? record.source
                } else if line.hasPrefix("last_updated =") {
                    record.lastUpdated = quotedValue(from: line)
                }
                marketplaces[name] = record
            case let .plugin(name):
                if line.hasPrefix("enabled =") {
                    plugins[name] = line.contains("true")
                }
            case .other:
                continue
            }
        }

        let marketplaceRecords = marketplaces.keys.sorted().map { key in
            let record = marketplaces[key, default: MutableMarketplace()]
            return CodexMarketplaceRecord(
                name: key,
                sourceType: record.sourceType,
                source: record.source,
                lastUpdated: record.lastUpdated
            )
        }
        let pluginRecords = plugins.keys.sorted().map { key in
            CodexPluginRecord(key: key, enabled: plugins[key] ?? false)
        }
        return (marketplaceRecords, pluginRecords, defaultModelName, [])
    }

    private func parseKeyValueOutput(_ output: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let separatorIndex = line.firstIndex(of: ":") else {
                continue
            }
            let key = line[..<separatorIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = line[line.index(after: separatorIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
            result[key] = value
        }
        return result
    }

    private func normalizedCLIValue(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "-" {
            return nil
        }
        return trimmed
    }

    private func parsedCLIList(_ value: String?) -> [String] {
        guard let normalized = normalizedCLIValue(value) else {
            return []
        }
        return normalized
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private func parsedCLIEnvironment(_ value: String?) -> [String: String] {
        guard let normalized = normalizedCLIValue(value) else {
            return [:]
        }
        var environment: [String: String] = [:]
        for component in normalized.split(separator: ",", omittingEmptySubsequences: true) {
            let pair = component.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else {
                continue
            }
            let key = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty == false && value.isEmpty == false {
                environment[key] = value
            }
        }
        return environment
    }

    private func resolveBinaryPath() throws -> String {
        var candidates: [String] = []
        if let cachedPath = UserDefaults.standard.string(forKey: cachedBinaryPathKey),
           cachedPath.isEmpty == false {
            candidates.append(cachedPath)
        }
        candidates.append(contentsOf: [
            NSString(string: "~/bin/codex").expandingTildeInPath,
            NSString(string: "~/.local/bin/codex").expandingTildeInPath,
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "/usr/bin/codex",
        ])
        candidates.append(contentsOf: nvmBinaryCandidates())

        let fileManager = FileManager.default
        for candidate in candidates where fileManager.isExecutableFile(atPath: candidate) {
            rememberBinaryPath(candidate)
            return candidate
        }

        let output = try? runWhich()
        if let output, output.isEmpty == false {
            rememberBinaryPath(output)
            return output
        }

        throw CodexCLIError.unavailable
    }

    private func runWhich() throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", "command -v codex 2>/dev/null || which codex 2>/dev/null"]
        process.environment = mergedEnvironment()

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()

        let output = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if process.terminationStatus != 0 {
            throw CodexCLIError.unavailable
        }
        return output
    }

    private func nvmBinaryCandidates() -> [String] {
        let root = URL(fileURLWithPath: NSString(string: "~/.nvm/versions/node").expandingTildeInPath, isDirectory: true)
        guard let versions = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return versions
            .sorted {
                let lhsDate = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rhsDate = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lhsDate > rhsDate
            }
            .map { $0.appendingPathComponent("bin/codex").path }
    }

    private func rememberBinaryPath(_ path: String) {
        UserDefaults.standard.set(path, forKey: cachedBinaryPathKey)
    }

    private func run(arguments: [String], binaryPath: String) throws -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = arguments
        process.environment = mergedEnvironment()

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        process.waitUntilExit()

        let standardOutput = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let standardError = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            let trimmedOutput = standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedError = standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            let message: String
            if trimmedOutput.isEmpty == false && trimmedOutput.contains("\"message\"") {
                message = trimmedOutput
            } else if trimmedError.isEmpty == false {
                message = trimmedError
            } else {
                message = trimmedOutput
            }
            throw CodexCLIError.commandFailed(message.isEmpty ? "Codex command failed." : message)
        }
        return CommandOutput(stdout: standardOutput, stderr: standardError)
    }

    private func mergedEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let inherited = environment["PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        environment["PATH"] = inherited.isEmpty ? defaultPATH : "\(defaultPATH):\(inherited)"
        return environment
    }

    private func quotedValue(from line: String) -> String? {
        guard let firstQuote = line.firstIndex(of: "\"") else {
            return nil
        }
        let suffix = line[line.index(after: firstQuote)...]
        guard let secondQuote = suffix.firstIndex(of: "\"") else {
            return nil
        }
        return String(suffix[..<secondQuote])
    }

    private func sanitizedMCPName(from displayName: String) -> String {
        let lowered = displayName.lowercased()
        let sanitized = lowered.map { character -> Character in
            if character.isLetter || character.isNumber {
                return character
            }
            return "-"
        }
        let joined = String(sanitized)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return joined.isEmpty ? "imported-server" : joined
    }

    private func cliModelArgument(for selectedModel: String?) -> String? {
        guard let selectedModel else {
            return nil
        }
        switch selectedModel {
        case "Codex default":
            return nil
        default:
            return selectedModel
        }
    }
}

private struct CommandOutput {
    var stdout: String
    var stderr: String
}
