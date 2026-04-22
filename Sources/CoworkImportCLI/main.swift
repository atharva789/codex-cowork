import CoworkCore
import Foundation

@main
struct CoworkImportCLI {
    static func main() async {
        do {
            let rootURL = try applicationSupportRoot()
            let store = try LocalStore(rootURL: rootURL)
            switch Command(rawValue: CommandLine.arguments.dropFirst().first ?? "import") ?? .importClaude {
            case .importClaude:
                let summary = try await ClaudeCoworkImporter().importAll(into: store)

                if summary.hasImportableData {
                    print("Imported \(summary.projectsImported) projects, \(summary.schedulesImported) schedules, \(summary.extensionsImported) extensions, and \(summary.permissionsImported) permission grants into \(rootURL.path)")
                } else {
                    print("No Claude cowork data was found to import.")
                }

                if !summary.warnings.isEmpty {
                    print("Warnings:")
                    for warning in summary.warnings {
                        print("- \(warning)")
                    }
                }
            case .verifySeed:
                let scenario = try await seedVerificationScenario(into: store)
                let projectCount = try await store.projects().count
                let taskSpecCount = try await store.taskSpecs().count
                let runCount = try await store.runs().count
                let scheduleCount = try await store.scheduledTasks().count
                print("Seeded verification tasks into \(rootURL.path)")
                print("Project: \(scenario.project.name)")
                print("Manual runs:")
                for run in scenario.manualRuns {
                    print("- \(run.summary)")
                }
                print("Scheduled task: \(scenario.schedule.name) due at \(scenario.schedule.nextFireAt?.formatted(date: .abbreviated, time: .standard) ?? "nil")")
                print("Store counts after seed: \(projectCount) projects, \(taskSpecCount) task specs, \(runCount) runs, \(scheduleCount) schedules")
            case .verifyReport:
                let report = try await verificationReport(from: store)
                print(report)
            case .validateMCP:
                let report = try await mcpValidationReport(from: store)
                print(report)
            }
        } catch {
            fputs("Import failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func applicationSupportRoot() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)

        let directory = baseURL.appendingPathComponent("CodexCowork", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }

    private enum Command: String {
        case importClaude = "import"
        case verifySeed = "verify-seed"
        case verifyReport = "verify-report"
        case validateMCP = "validate-mcp"
    }

    private struct VerificationScenario {
        var project: Project
        var manualRuns: [TaskRun]
        var schedule: ScheduledTask
    }

    private static func seedVerificationScenario(into store: LocalStore) async throws -> VerificationScenario {
        let now = Date()
        let workspacePath = FileManager.default.currentDirectoryPath

        let existingProjects = try await store.projects()
        var project = existingProjects.first(where: { $0.name == "Verification Lab" }) ?? Project(
            name: "Verification Lab",
            instructions: "Use this project to validate that local automation, scheduled execution, and artifact rendering behave correctly before broader rollout.",
            bookmarks: [WorkspaceBookmark(displayPath: workspacePath, isSecurityScoped: false)],
            memorySummary: "Temporary verification workspace for end-to-end automation checks.",
            createdAt: now,
            updatedAt: now
        )
        if project.bookmarks.isEmpty {
            project.bookmarks = [WorkspaceBookmark(displayPath: workspacePath, isSecurityScoped: false)]
        }
        project.updatedAt = now
        try await store.save(project: project)

        let digestSpec = TaskSpec(
            objective: "Create a workspace digest for the verification project and identify the most important automation gaps.",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileSearch, .fileWrite, .reasoning],
            disallowedActions: [],
            outputContract: "Produce a deterministic local report artifact.",
            rollbackPreference: .gitAware,
            createdAt: now
        )
        try await store.save(taskSpec: digestSpec)
        var digestRun = TaskRun(
            taskSpecID: digestSpec.id,
            state: .queued,
            summary: "Workspace digest verification task",
            createdAt: now,
            updatedAt: now
        )
        try digestRun.transition(to: .planning, at: now, summary: digestRun.summary)
        try await store.save(run: digestRun)

        let shellSpec = TaskSpec(
            objective: "shell: pwd && find Sources -maxdepth 2 -type f | sort | head -n 10",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .shellExec, .fileWrite],
            disallowedActions: [],
            outputContract: "Capture local shell output into an artifact.",
            rollbackPreference: .gitAware,
            createdAt: now
        )
        try await store.save(taskSpec: shellSpec)
        var shellRun = TaskRun(
            taskSpecID: shellSpec.id,
            state: .queued,
            summary: "Shell verification task",
            createdAt: now,
            updatedAt: now
        )
        try shellRun.transition(to: .planning, at: now, summary: shellRun.summary)
        try await store.save(run: shellRun)

        let remoteSpec = TaskSpec(
            objective: "Check for new arxiv papers about local-first coding agents and draft a connector/browser execution plan.",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.browserDOM, .browserDownload, .reasoning, .fileWrite],
            disallowedActions: [],
            outputContract: "Produce a connector diagnostic if browser automation is not yet wired.",
            rollbackPreference: .gitAware,
            createdAt: now
        )
        try await store.save(taskSpec: remoteSpec)
        var remoteRun = TaskRun(
            taskSpecID: remoteSpec.id,
            state: .queued,
            summary: "Remote connector verification task",
            createdAt: now,
            updatedAt: now
        )
        try remoteRun.transition(to: .planning, at: now, summary: remoteRun.summary)
        try await store.save(run: remoteRun)

        let scheduleSpec = TaskSpec(
            objective: "Generate a deterministic local automation report for the verification workspace and summarize product gaps.",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileSearch, .fileWrite, .reasoning],
            disallowedActions: [],
            outputContract: "Produce a scheduled report artifact.",
            rollbackPreference: .gitAware,
            createdAt: now
        )
        try await store.save(taskSpec: scheduleSpec)

        let schedule = ScheduledTask(
            name: "Verification Scheduled Report",
            taskSpec: scheduleSpec,
            cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: "America/New_York"),
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 600,
            idempotencyKey: "verification-scheduled-report",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            enabled: true,
            nextFireAt: now.addingTimeInterval(-5),
            sourceDescription: "Verification schedule created from the CLI to exercise the desktop scheduler.",
            createdAt: now,
            updatedAt: now
        )
        try await store.save(scheduledTask: schedule)

        try await store.append(
            event: AgentEvent(
                kind: .diagnostic,
                message: "Seeded verification scenario from CoworkImportCLI.",
                projectID: project.id,
                metadata: ["workspace_path": workspacePath],
                timestamp: now
            )
        )

        return VerificationScenario(project: project, manualRuns: [digestRun, shellRun, remoteRun], schedule: schedule)
    }

    private static func verificationReport(from store: LocalStore) async throws -> String {
        let projects = try await store.projects()
        guard let project = projects.first(where: { $0.name == "Verification Lab" }) else {
            return "No Verification Lab project found."
        }

        let taskSpecs = try await store.taskSpecs(projectID: project.id)
        let specIDs = Set(taskSpecs.map(\.id))
        let runs = (try await store.runs()).filter { specIDs.contains($0.taskSpecID) }
        let schedules = (try await store.scheduledTasks()).filter { $0.taskSpec.projectID == project.id }

        let artifactsRoot = try applicationSupportRoot().appendingPathComponent("Artifacts", isDirectory: true)
        let fileManager = FileManager.default
        var lines: [String] = []
        lines.append("Verification Lab report")
        lines.append("Project: \(project.name)")
        lines.append("Schedules: \(schedules.count)")
        lines.append("Runs: \(runs.count)")

        for run in runs.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            lines.append("")
            lines.append("Run \(run.id.uuidString)")
            lines.append("State: \(run.state.rawValue)")
            lines.append("Summary: \(run.summary)")
            if let failureSummary = run.failureSummary {
                lines.append("Failure: \(failureSummary)")
            }

            let runDirectory = artifactsRoot.appendingPathComponent(run.id.uuidString, isDirectory: true)
            if
                fileManager.fileExists(atPath: runDirectory.path),
                let files = try? fileManager.contentsOfDirectory(at: runDirectory, includingPropertiesForKeys: nil).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }),
                !files.isEmpty
            {
                for file in files {
                    lines.append("Artifact: \(file.lastPathComponent)")
                    if let preview = try? String(contentsOf: file, encoding: .utf8) {
                        lines.append(preview.split(separator: "\n").prefix(8).joined(separator: "\n"))
                    }
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func mcpValidationReport(from store: LocalStore) async throws -> String {
        let runtime = try codexRuntimeInventory()
        let validator = MCPValidator(clientName: "Codex Cowork CLI", clientVersion: "1.0")
        let results = await validator.validateAll(runtime.mcpServers)
        let importedExtensions = try await store.compatibleExtensions()
        let launchableExtensionConfigurations = importedExtensions.compactMap { extensionRecord -> MCPServerConfiguration? in
            guard let launchCommand = extensionRecord.launchCommand, launchCommand.isEmpty == false else {
                return nil
            }
            return MCPServerConfiguration(
                name: extensionRecord.displayName,
                transport: "stdio",
                authSummary: "Imported from Claude Desktop",
                enabled: extensionRecord.enabled,
                command: launchCommand,
                arguments: extensionRecord.launchArguments,
                environment: extensionRecord.launchEnvironment,
                workingDirectory: extensionRecord.installPath,
                url: nil
            )
        }
        let extensionValidationResults = await validator.validateAll(launchableExtensionConfigurations)

        var lines: [String] = []
        lines.append("Codex Cowork MCP validation report")
        lines.append("Generated: \(Date().formatted(date: .abbreviated, time: .standard))")
        lines.append("")
        lines.append("Codex marketplaces")
        if runtime.marketplaces.isEmpty {
            lines.append("- none")
        } else {
            for marketplace in runtime.marketplaces {
                lines.append("- \(marketplace.name): \(marketplace.sourceType) · \(marketplace.source)")
            }
        }

        lines.append("")
        lines.append("Codex plugins")
        if runtime.plugins.isEmpty {
            lines.append("- none")
        } else {
            for plugin in runtime.plugins {
                lines.append("- \(plugin.name): \(plugin.enabled ? "enabled" : "disabled")")
            }
        }

        lines.append("")
        lines.append("Configured Codex MCP servers")
        if results.isEmpty {
            lines.append("- none")
        } else {
            for result in results {
                lines.append("- \(result.name): \(result.status.rawValue) · \(result.summary)")
                lines.append("  transport: \(result.transport)")
                lines.append("  tools/prompts/resources: \(result.toolCount)/\(result.promptCount)/\(result.resourceCount)")
                if let serverName = result.serverName {
                    lines.append("  server: \(serverName)\(result.serverVersion.map { " \($0)" } ?? "")")
                }
                for detailLine in result.detail.split(separator: "\n", omittingEmptySubsequences: true) {
                    lines.append("  \(detailLine)")
                }
            }
        }

        lines.append("")
        lines.append("Imported Claude-compatible extensions")
        if importedExtensions.isEmpty {
            lines.append("- none")
        } else {
            for extensionRecord in importedExtensions.sorted(by: { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }) {
                let launchSummary = extensionRecord.launchCommand.map { "\($0) \(extensionRecord.launchArguments.joined(separator: " "))".trimmingCharacters(in: .whitespacesAndNewlines) } ?? "review required"
                lines.append("- \(extensionRecord.displayName): \(extensionRecord.sourceKind.rawValue)")
                lines.append("  used: \(extensionRecord.inUse ? "yes" : "no") · enabled: \(extensionRecord.enabled ? "yes" : "no")")
                lines.append("  launch: \(launchSummary)")
                lines.append("  tools: \(extensionRecord.toolDescriptors.count)")
                lines.append("  notes: \(extensionRecord.compatibilityNotes)")
            }
        }

        lines.append("")
        lines.append("Launchable imported extension validation")
        if extensionValidationResults.isEmpty {
            lines.append("- none")
        } else {
            for result in extensionValidationResults {
                lines.append("- \(result.name): \(result.status.rawValue) · \(result.summary)")
                lines.append("  transport: \(result.transport)")
                lines.append("  tools/prompts/resources: \(result.toolCount)/\(result.promptCount)/\(result.resourceCount)")
                for detailLine in result.detail.split(separator: "\n", omittingEmptySubsequences: true) {
                    lines.append("  \(detailLine)")
                }
            }
        }

        return lines.joined(separator: "\n")
    }

    private struct RuntimeMarketplace {
        var name: String
        var sourceType: String
        var source: String
    }

    private struct RuntimePlugin {
        var name: String
        var enabled: Bool
    }

    private struct RuntimeInventory {
        var mcpServers: [MCPServerConfiguration]
        var marketplaces: [RuntimeMarketplace]
        var plugins: [RuntimePlugin]
    }

    private static func codexRuntimeInventory() throws -> RuntimeInventory {
        let binaryPath = try resolveCodexBinaryPath()
        let listOutput = try runCodex(arguments: ["mcp", "list"], binaryPath: binaryPath)
        let summaries = parseMCPListSummaries(from: listOutput.stdout)
        let servers = try summaries.keys.sorted().map { name in
            let details = try runCodex(arguments: ["mcp", "get", name], binaryPath: binaryPath).stdout
            let detailMap = parseKeyValueOutput(details)
            return MCPServerConfiguration(
                name: name,
                transport: detailMap["transport"] ?? "unknown",
                authSummary: summaries[name]?.auth,
                enabled: (detailMap["enabled"] ?? "true") == "true",
                command: normalizedValue(detailMap["command"]),
                arguments: parsedArgumentList(detailMap["args"]),
                environment: parsedEnvironment(detailMap["env"]),
                workingDirectory: normalizedValue(detailMap["cwd"]),
                url: normalizedValue(detailMap["url"])
            )
        }

        let configuration = parseCodexConfiguration()
        return RuntimeInventory(
            mcpServers: servers,
            marketplaces: configuration.marketplaces,
            plugins: configuration.plugins
        )
    }

    private static func resolveCodexBinaryPath() throws -> String {
        let candidates = [
            NSString(string: "~/bin/codex").expandingTildeInPath,
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            "/usr/bin/codex",
        ]

        let fileManager = FileManager.default
        for candidate in candidates where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = ["codex"]
        let stdout = Pipe()
        process.standardOutput = stdout
        try process.run()
        process.waitUntilExit()
        let output = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if process.terminationStatus == 0, output.isEmpty == false {
            return output
        }
        throw CocoaError(.fileNoSuchFile)
    }

    private struct CommandOutput {
        var stdout: String
        var stderr: String
    }

    private static func runCodex(arguments: [String], binaryPath: String) throws -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = arguments

        var environment = ProcessInfo.processInfo.environment
        let inherited = environment["PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let defaultPATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = inherited.isEmpty ? defaultPATH : "\(defaultPATH):\(inherited)"
        process.environment = environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()

        let standardOutput = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let standardError = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "CodexCoworkCLI",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: standardError.isEmpty ? standardOutput : standardError]
            )
        }
        return CommandOutput(stdout: standardOutput, stderr: standardError)
    }

    private static func parseMCPListSummaries(from output: String) -> [String: (status: String, auth: String)] {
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

    private static func parseKeyValueOutput(_ output: String) -> [String: String] {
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

    private static func normalizedValue(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "-" {
            return nil
        }
        return trimmed
    }

    private static func parsedArgumentList(_ value: String?) -> [String] {
        guard let normalized = normalizedValue(value) else {
            return []
        }
        return normalized
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private static func parsedEnvironment(_ value: String?) -> [String: String] {
        guard let normalized = normalizedValue(value) else {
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

    private static func parseCodexConfiguration() -> (marketplaces: [RuntimeMarketplace], plugins: [RuntimePlugin]) {
        let configURL = URL(fileURLWithPath: NSString(string: "~/.codex/config.toml").expandingTildeInPath)
        guard let contents = try? String(contentsOf: configURL, encoding: .utf8) else {
            return ([], [])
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
        }

        var section: Section = .root
        var marketplaces: [String: MutableMarketplace] = [:]
        var plugins: [String: Bool] = [:]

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
            case let .marketplace(name):
                var marketplace = marketplaces[name, default: MutableMarketplace()]
                if line.hasPrefix("source_type =") {
                    marketplace.sourceType = quotedValue(from: line) ?? marketplace.sourceType
                } else if line.hasPrefix("source =") {
                    marketplace.source = quotedValue(from: line) ?? marketplace.source
                }
                marketplaces[name] = marketplace
            case let .plugin(name):
                if line.hasPrefix("enabled =") {
                    plugins[name] = line.contains("true")
                }
            case .root, .other:
                continue
            }
        }

        return (
            marketplaces: marketplaces.keys.sorted().map { key in
                let marketplace = marketplaces[key, default: MutableMarketplace()]
                return RuntimeMarketplace(name: key, sourceType: marketplace.sourceType, source: marketplace.source)
            },
            plugins: plugins.keys.sorted().map { key in
                RuntimePlugin(name: key, enabled: plugins[key] ?? false)
            }
        )
    }

    private static func quotedValue(from line: String) -> String? {
        guard let firstQuote = line.firstIndex(of: "\"") else {
            return nil
        }
        let suffix = line[line.index(after: firstQuote)...]
        guard let secondQuote = suffix.firstIndex(of: "\"") else {
            return nil
        }
        return String(suffix[..<secondQuote])
    }
}
