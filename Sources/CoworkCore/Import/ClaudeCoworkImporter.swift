import Foundation
import SQLite3

public struct ClaudeCoworkImportPaths: Sendable, Equatable {
    public var claudeDocumentsRoot: URL
    public var claudeSupportRoot: URL
    public var connectorDatabaseURL: URL

    public init(
        claudeDocumentsRoot: URL,
        claudeSupportRoot: URL,
        connectorDatabaseURL: URL
    ) {
        self.claudeDocumentsRoot = claudeDocumentsRoot
        self.claudeSupportRoot = claudeSupportRoot
        self.connectorDatabaseURL = connectorDatabaseURL
    }

    public static func `default`(homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser) -> ClaudeCoworkImportPaths {
        ClaudeCoworkImportPaths(
            claudeDocumentsRoot: homeDirectoryURL.appendingPathComponent("Documents/Claude", isDirectory: true),
            claudeSupportRoot: homeDirectoryURL.appendingPathComponent("Library/Application Support/Claude", isDirectory: true),
            connectorDatabaseURL: homeDirectoryURL.appendingPathComponent(".cc-connector/monitor.db")
        )
    }
}

public struct ClaudeCoworkImportSummary: Sendable, Equatable {
    public var projectsImported: Int
    public var taskSpecsImported: Int
    public var schedulesImported: Int
    public var permissionsImported: Int
    public var extensionsImported: Int
    public var warnings: [String]
    public var importedAt: Date

    public init(
        projectsImported: Int,
        taskSpecsImported: Int,
        schedulesImported: Int,
        permissionsImported: Int,
        extensionsImported: Int,
        warnings: [String],
        importedAt: Date
    ) {
        self.projectsImported = projectsImported
        self.taskSpecsImported = taskSpecsImported
        self.schedulesImported = schedulesImported
        self.permissionsImported = permissionsImported
        self.extensionsImported = extensionsImported
        self.warnings = warnings
        self.importedAt = importedAt
    }

    public var totalImportedRecords: Int {
        projectsImported + taskSpecsImported + schedulesImported + permissionsImported + extensionsImported
    }

    public var hasImportableData: Bool {
        totalImportedRecords > 0
    }
}

public struct ClaudeCoworkImportedData: Sendable {
    public var projects: [Project]
    public var taskSpecs: [TaskSpec]
    public var scheduledTasks: [ScheduledTask]
    public var permissionGrants: [PermissionGrant]
    public var compatibleExtensions: [CompatibleExtension]
    public var warnings: [String]
    public var importedAt: Date

    public init(
        projects: [Project],
        taskSpecs: [TaskSpec],
        scheduledTasks: [ScheduledTask],
        permissionGrants: [PermissionGrant],
        compatibleExtensions: [CompatibleExtension],
        warnings: [String],
        importedAt: Date
    ) {
        self.projects = projects
        self.taskSpecs = taskSpecs
        self.scheduledTasks = scheduledTasks
        self.permissionGrants = permissionGrants
        self.compatibleExtensions = compatibleExtensions
        self.warnings = warnings
        self.importedAt = importedAt
    }

    public var summary: ClaudeCoworkImportSummary {
        ClaudeCoworkImportSummary(
            projectsImported: projects.count,
            taskSpecsImported: taskSpecs.count,
            schedulesImported: scheduledTasks.count,
            permissionsImported: permissionGrants.count,
            extensionsImported: compatibleExtensions.count,
            warnings: warnings,
            importedAt: importedAt
        )
    }
}

public struct ClaudeCoworkImporter: Sendable {
    public var paths: ClaudeCoworkImportPaths

    public init(paths: ClaudeCoworkImportPaths = .default()) {
        self.paths = paths
    }

    public func collect(now: Date = Date()) throws -> ClaudeCoworkImportedData {
        let importedAt = now
        var warnings: [String] = []
        var registry = ProjectRegistry(importedAt: importedAt)

        for project in try loadDashboardProjects(importedAt: importedAt, warnings: &warnings) {
            registry.register(project)
        }
        for project in try loadDocumentProjects(importedAt: importedAt, warnings: &warnings) {
            registry.register(project)
        }

        let usageIndex = try loadExtensionUsage(warnings: &warnings)
        let compatibleExtensions = try loadCompatibleExtensions(
            usageIndex: usageIndex,
            importedAt: importedAt,
            warnings: &warnings
        )
        let permissionGrants = try loadPermissionGrants(importedAt: importedAt, warnings: &warnings)
        let scheduledImport = try loadScheduledTasks(
            into: &registry,
            importedAt: importedAt,
            warnings: &warnings
        )

        return ClaudeCoworkImportedData(
            projects: registry.projects,
            taskSpecs: scheduledImport.taskSpecs,
            scheduledTasks: scheduledImport.scheduledTasks,
            permissionGrants: permissionGrants,
            compatibleExtensions: compatibleExtensions,
            warnings: warnings,
            importedAt: importedAt
        )
    }

    public func importAll(into store: LocalStore, now: Date = Date()) async throws -> ClaudeCoworkImportSummary {
        let imported = try collect(now: now)

        for project in imported.projects {
            try await store.save(project: project)
        }
        for taskSpec in imported.taskSpecs {
            try await store.save(taskSpec: taskSpec)
        }
        for scheduledTask in imported.scheduledTasks {
            try await store.save(scheduledTask: scheduledTask)
        }
        for permissionGrant in imported.permissionGrants {
            try await store.save(permissionGrant: permissionGrant)
        }
        try await store.replaceCompatibleExtensions(with: imported.compatibleExtensions)

        if imported.summary.hasImportableData {
            try await store.append(
                event: AgentEvent(
                    kind: .projectUpdated,
                    message: "Imported Claude Cowork data into the local-first store.",
                    metadata: [
                        "projects": String(imported.summary.projectsImported),
                        "schedules": String(imported.summary.schedulesImported),
                        "extensions": String(imported.summary.extensionsImported),
                        "permissions": String(imported.summary.permissionsImported),
                    ],
                    timestamp: now
                )
            )
        }

        return imported.summary
    }
}

private struct ClaudeSkillFile {
    var name: String
    var description: String
    var body: String
    var fileURL: URL
    var createdAt: Date
}

private struct ParsedCadence {
    var cadence: ScheduleCadence
    var enabled: Bool
    var notes: [String]
}

private struct ImportedSchedules {
    var taskSpecs: [TaskSpec]
    var scheduledTasks: [ScheduledTask]
}

private struct ExtensionUsage {
    var usedTools: Set<String> = []
    var sessionCount = 0
    var lastUsedAt: Date?
}

private struct ClaudeDesktopConfigFile: Decodable {
    var mcpServers: [String: ClaudeDesktopMCPServer]?
    var preferences: ClaudeDesktopPreferences?
}

private struct ClaudeDesktopMCPServer: Decodable {
    var command: String?
    var args: [String]?
    var env: [String: String]?
}

private struct ClaudeDesktopPreferences: Decodable {
    var localAgentModeTrustedFolders: [String]?
    var allowAllBrowserActions: Bool?
    var dispatchTrustedCodeWorkspaces: [String]?
}

private struct ClaudeExtensionsInstallationsFile: Decodable {
    var extensions: [String: ClaudeInstalledExtension]
}

private struct ClaudeInstalledExtension: Decodable {
    var id: String
    var version: String?
    var installedAt: String?
    var manifest: ClaudeExtensionManifest?
    var source: String?
}

private struct ClaudeExtensionManifest: Decodable {
    var name: String?
    var displayName: String?
    var version: String?
    var description: String?
    var server: ClaudeExtensionServer?
    var tools: [ClaudeExtensionTool]?

    enum CodingKeys: String, CodingKey {
        case name
        case displayName = "display_name"
        case version
        case description
        case server
        case tools
    }
}

private struct ClaudeExtensionServer: Decodable {
    var mcpConfig: ClaudeExtensionMCPConfig?

    enum CodingKeys: String, CodingKey {
        case mcpConfig = "mcp_config"
    }
}

private struct ClaudeExtensionMCPConfig: Decodable {
    var command: String?
    var args: [String]?
    var env: [String: String]?
}

private struct ClaudeExtensionTool: Decodable {
    var name: String
    var description: String?
}

private struct ClaudeExtensionSettings: Decodable {
    var isEnabled: Bool?
}

private struct ClaudeCodeSession: Decodable {
    var createdAt: Double?
    var lastActivityAt: Double?
    var enabledMcpTools: [String: Bool]?
}

private struct ProjectRegistry {
    private(set) var projectsByID: [UUID: Project] = [:]
    private var aliasToID: [String: UUID] = [:]
    private let importedAt: Date

    init(importedAt: Date) {
        self.importedAt = importedAt
    }

    var projects: [Project] {
        projectsByID.values.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    mutating func register(_ project: Project) {
        projectsByID[project.id] = project
        for alias in aliases(for: project) {
            aliasToID[normalizeAlias(alias)] = project.id
        }
    }

    mutating func append(scheduleID: UUID, to projectID: UUID) {
        guard var project = projectsByID[projectID] else {
            return
        }
        if !project.scheduleIDs.contains(scheduleID) {
            project.scheduleIDs.append(scheduleID)
            project.updatedAt = importedAt
            projectsByID[projectID] = project
        }
    }

    mutating func resolveProjectID(for skill: ClaudeSkillFile) -> UUID {
        let projectKey = explicitProjectKey(in: skill.body)
            ?? inferredProjectKey(for: skill.name, description: skill.description, body: skill.body)

        if let projectKey,
           let existingID = projectID(forProjectKey: projectKey, skill: skill) {
            return existingID
        }

        let derived = derivedProject(for: skill, projectKey: projectKey)
        register(derived)
        return derived.id
    }

    private func projectID(forProjectKey key: String, skill: ClaudeSkillFile) -> UUID? {
        let normalizedKey = normalizeAlias(key)
        if let matched = aliasToID[normalizedKey] {
            return matched
        }

        switch normalizedKey {
        case "getvipinresearch":
            return projectsByID.values.first(where: { $0.name.localizedCaseInsensitiveContains("LLM & ML Research") })?.id
        case "chem111":
            return projectsByID.values.first(where: { normalizeAlias($0.name) == "chem111" })?.id
        case "ciscooutshift", "ciscogetcracked":
            return projectsByID.values.first(where: { normalizeAlias($0.name).contains("cisco") })?.id
        case "cclabsoutreach":
            return projectsByID.values.first(where: { normalizeAlias($0.name).contains("cclabs") })?.id
        case "outreachandhiring":
            return projectsByID.values.first(where: { normalizeAlias($0.name).contains("outreachandhiring") })?.id
        default:
            if normalizeAlias(skill.description).contains(normalizedKey) {
                return projectsByID.values.first(where: { normalizeAlias($0.name).contains(normalizedKey) })?.id
            }
            return nil
        }
    }

    private func derivedProject(for skill: ClaudeSkillFile, projectKey: String?) -> Project {
        let key = projectKey ?? "claude-scheduled-tasks"
        let stableKey = "claude-derived-project:\(key)"
        let id = StableIdentifier.uuid(for: stableKey)
        let name = derivedProjectName(for: key, skill: skill)
        let note = "Derived locally from Claude scheduled task metadata because Claude Desktop did not expose a matching standalone project record."

        return Project(
            id: id,
            name: name,
            instructions: "Imported compatibility project for Claude scheduled task workflows.",
            memorySummary: note,
            origin: ImportedDataOrigin(system: "claude_cowork_derived_project", identifier: key, reference: skill.fileURL.path),
            importNotes: note,
            createdAt: skill.createdAt,
            updatedAt: importedAt
        )
    }

    private func aliases(for project: Project) -> [String] {
        var values: [String] = [project.name]

        if let origin = project.origin {
            values.append(origin.identifier)
            if let reference = origin.reference {
                values.append(URL(fileURLWithPath: reference).lastPathComponent)
            }
        }

        for bookmark in project.bookmarks {
            values.append(URL(fileURLWithPath: bookmark.displayPath).lastPathComponent)
        }

        return values
    }

    private func explicitProjectKey(in body: String) -> String? {
        let pattern = #"project_id\s*=\s*'([^']+)'"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }
        let bodyRange = NSRange(body.startIndex..<body.endIndex, in: body)
        guard
            let match = regex.firstMatch(in: body, range: bodyRange),
            let range = Range(match.range(at: 1), in: body)
        else {
            return nil
        }
        return String(body[range])
    }

    private func inferredProjectKey(for name: String, description: String, body: String) -> String? {
        let loweredName = name.lowercased()
        let loweredDescription = description.lowercased()
        let loweredBody = body.lowercased()

        if loweredName.hasPrefix("cc-") || loweredBody.contains("cc-labs-outreach") {
            return "cc-labs-outreach"
        }
        if loweredName.hasPrefix("outreach-") || loweredBody.contains("outreach-and-hiring") {
            return "outreach-and-hiring"
        }
        if loweredName.hasPrefix("cowork-") || loweredBody.contains("vipin chaudhary") {
            return "get-vipin-research"
        }
        if loweredName.contains("aleks") || loweredDescription.contains("chem 111") || loweredBody.contains("chem 111") {
            return "chem-111"
        }
        if loweredName.contains("cisco") || loweredBody.contains("cisco outshift") {
            return "cisco-outshift"
        }
        if loweredName.contains("immigration") {
            return "immigration-docs"
        }
        if loweredName.contains("campus-opportunities") {
            return "campus-opportunities"
        }
        return nil
    }

    private func derivedProjectName(for projectKey: String, skill: ClaudeSkillFile) -> String {
        switch normalizeAlias(projectKey) {
        case "cclabsoutreach":
            return "CC Labs Outreach"
        case "outreachandhiring":
            return "Outreach and Hiring"
        case "getvipinresearch":
            return "LLM & ML Research — 2026/7 Hiring Dashboard"
        case "chem111":
            return "Chem 111"
        case "ciscooutshift", "ciscogetcracked":
            return "Cisco Outshift"
        case "immigrationdocs":
            return "Immigration & Tax Documents"
        case "campusopportunities":
            return "Campus Opportunities"
        default:
            return skill.name.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }
}

private extension ClaudeCoworkImporter {
    func loadDashboardProjects(importedAt: Date, warnings: inout [String]) throws -> [Project] {
        guard FileManager.default.fileExists(atPath: paths.connectorDatabaseURL.path) else {
            return []
        }

        var handle: OpaquePointer?
        guard sqlite3_open_v2(paths.connectorDatabaseURL.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown SQLite error"
            if let handle {
                sqlite3_close(handle)
            }
            warnings.append("Could not read Claude cowork dashboard database: \(message)")
            return []
        }
        defer { sqlite3_close(handle) }

        let sql = """
        SELECT id, name, topic, description, system_prompt, working_directory, created_at, message_count
        FROM dashboards
        ORDER BY created_at DESC;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            warnings.append("Could not prepare Claude dashboard query.")
            return []
        }
        defer { sqlite3_finalize(statement) }

        var projects: [Project] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let dashboardID = textColumn(statement, index: 0) ?? UUID().uuidString
            let name = textColumn(statement, index: 1) ?? "Claude Dashboard"
            let topic = textColumn(statement, index: 2) ?? ""
            let description = textColumn(statement, index: 3) ?? ""
            let systemPrompt = textColumn(statement, index: 4) ?? ""
            let workingDirectory = textColumn(statement, index: 5)
            let createdAt = parseISODate(textColumn(statement, index: 6)) ?? importedAt
            let messageCount = Int(sqlite3_column_int(statement, 7))

            let instructions = joinedText([
                systemPrompt.isEmpty ? nil : systemPrompt,
                description.isEmpty ? nil : description,
            ], separator: "\n\n")
            let summary = description.isEmpty
                ? "\(topic.capitalized) dashboard imported from Claude cowork (\(messageCount) messages)."
                : "\(description) (\(messageCount) messages)"

            let bookmarks: [WorkspaceBookmark]
            if let workingDirectory, !workingDirectory.isEmpty {
                bookmarks = [
                    WorkspaceBookmark(
                        displayPath: workingDirectory,
                        isSecurityScoped: false,
                        createdAt: importedAt
                    ),
                ]
            } else {
                bookmarks = []
            }

            let project = Project(
                id: StableIdentifier.uuid(for: "claude-dashboard:\(dashboardID)"),
                name: name,
                instructions: instructions.isEmpty ? "Imported from Claude cowork dashboard metadata." : instructions,
                bookmarks: bookmarks,
                memorySummary: summary,
                origin: ImportedDataOrigin(
                    system: "claude_cowork_dashboard",
                    identifier: dashboardID,
                    reference: paths.connectorDatabaseURL.path
                ),
                createdAt: createdAt,
                updatedAt: importedAt
            )
            projects.append(project)
        }

        return projects
    }

    func loadDocumentProjects(importedAt: Date, warnings: inout [String]) throws -> [Project] {
        let projectsRoot = paths.claudeDocumentsRoot.appendingPathComponent("Projects", isDirectory: true)
        guard FileManager.default.fileExists(atPath: projectsRoot.path) else {
            return []
        }

        let entries = try FileManager.default.contentsOfDirectory(
            at: projectsRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        )

        return try entries.compactMap { url in
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .creationDateKey])
            guard values.isDirectory == true else {
                return nil
            }

            let children = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            let markdownFile = children
                .filter { ["md", "markdown"].contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
                .first
            let instructions = markdownFile.flatMap { try? fileExcerpt(at: $0, limit: 700) }
                ?? "Imported from Claude Desktop project folder \(url.lastPathComponent)."
            let filePreview = children
                .prefix(4)
                .map(\.lastPathComponent)
                .joined(separator: ", ")
            let summary = filePreview.isEmpty
                ? "Imported from Claude Desktop project files."
                : "\(children.count) files imported: \(filePreview)"

            return Project(
                id: StableIdentifier.uuid(for: "claude-doc-project:\(url.path)"),
                name: url.lastPathComponent,
                instructions: instructions,
                bookmarks: [
                    WorkspaceBookmark(
                        displayPath: url.path,
                        isSecurityScoped: false,
                        createdAt: importedAt
                    ),
                ],
                memorySummary: summary,
                origin: ImportedDataOrigin(
                    system: "claude_desktop_project_folder",
                    identifier: url.lastPathComponent,
                    reference: url.path
                ),
                createdAt: values.creationDate ?? importedAt,
                updatedAt: importedAt
            )
        }
    }

    func loadScheduledTasks(
        into registry: inout ProjectRegistry,
        importedAt: Date,
        warnings: inout [String]
    ) throws -> ImportedSchedules {
        let schedulesRoot = paths.claudeDocumentsRoot.appendingPathComponent("Scheduled", isDirectory: true)
        guard FileManager.default.fileExists(atPath: schedulesRoot.path) else {
            return ImportedSchedules(taskSpecs: [], scheduledTasks: [])
        }

        let skillURLs = try FileManager.default.contentsOfDirectory(
            at: schedulesRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
        .map { $0.appendingPathComponent("SKILL.md") }
        .filter { FileManager.default.fileExists(atPath: $0.path) }

        let scheduler = SchedulerEngine()
        var taskSpecs: [TaskSpec] = []
        var scheduledTasks: [ScheduledTask] = []

        for skillURL in skillURLs {
            do {
                let skill = try parseSkillFile(at: skillURL)
                let projectID = registry.resolveProjectID(for: skill)
                let cadence = parseCadence(from: skill.description)

                let taskSpec = TaskSpec(
                    id: StableIdentifier.uuid(for: "claude-task-spec:\(skillURL.path)"),
                    objective: skill.description,
                    projectID: projectID,
                    autonomyMode: .autonomous,
                    allowedTools: ToolKind.allCases,
                    disallowedActions: [],
                    outputContract: skill.body,
                    rollbackPreference: skill.body.localizedCaseInsensitiveContains("git") ? .gitAware : .snapshot,
                    createdAt: skill.createdAt
                )

                var scheduledTask = ScheduledTask(
                    id: StableIdentifier.uuid(for: "claude-scheduled-task:\(skillURL.path)"),
                    name: skill.name,
                    taskSpec: taskSpec,
                    cadence: cadence.cadence,
                    powerPolicy: cadence.enabled ? .wakeOnAC : .bestEffort,
                    wakeLeadTime: cadence.enabled ? 120 : 0,
                    catchUpPolicy: .runImmediately(maximumLateness: 21_600),
                    maxRuntime: 1_800,
                    idempotencyKey: skill.name,
                    replayPolicy: .retryLatest,
                    maxConcurrency: 1,
                    retryBudget: 2,
                    enabled: cadence.enabled,
                    nextFireAt: nil,
                    sourceDescription: skill.description,
                    origin: ImportedDataOrigin(
                        system: "claude_cowork_schedule",
                        identifier: skill.name,
                        reference: skillURL.path
                    ),
                    importNotes: cadence.notes.isEmpty ? nil : cadence.notes.joined(separator: " "),
                    createdAt: skill.createdAt,
                    updatedAt: importedAt
                )

                if cadence.enabled {
                    scheduledTask.nextFireAt = scheduler.nextFireDate(for: scheduledTask, after: importedAt)
                }

                taskSpecs.append(taskSpec)
                scheduledTasks.append(scheduledTask)
                registry.append(scheduleID: scheduledTask.id, to: projectID)
            } catch {
                warnings.append("Failed to import scheduled task at \(skillURL.path): \(error.localizedDescription)")
            }
        }

        return ImportedSchedules(taskSpecs: taskSpecs, scheduledTasks: scheduledTasks)
    }

    func loadPermissionGrants(importedAt: Date, warnings: inout [String]) throws -> [PermissionGrant] {
        let configURL = paths.claudeSupportRoot.appendingPathComponent("claude_desktop_config.json")
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            return []
        }

        let config = try decode(ClaudeDesktopConfigFile.self, from: configURL)
        let preferences = config.preferences

        var grants: [PermissionGrant] = []

        for path in preferences?.localAgentModeTrustedFolders ?? [] {
            grants.append(makePermissionGrant(
                actionClass: .fileRead,
                scope: .path(path),
                identifier: "claude-trusted-folder-read:\(path)",
                reference: configURL.path,
                importedAt: importedAt
            ))
            grants.append(makePermissionGrant(
                actionClass: .fileWrite,
                scope: .path(path),
                identifier: "claude-trusted-folder-write:\(path)",
                reference: configURL.path,
                importedAt: importedAt
            ))
        }

        for path in preferences?.dispatchTrustedCodeWorkspaces ?? [] {
            grants.append(makePermissionGrant(
                actionClass: .shellExec,
                scope: .path(path),
                identifier: "claude-code-workspace-shell:\(path)",
                reference: configURL.path,
                importedAt: importedAt
            ))
            grants.append(makePermissionGrant(
                actionClass: .git,
                scope: .path(path),
                identifier: "claude-code-workspace-git:\(path)",
                reference: configURL.path,
                importedAt: importedAt
            ))
        }

        if preferences?.allowAllBrowserActions == true {
            grants.append(makePermissionGrant(
                actionClass: .browser,
                scope: .global,
                identifier: "claude-browser-global",
                reference: configURL.path,
                importedAt: importedAt
            ))
        }

        return deduplicate(grants)
    }

    func loadCompatibleExtensions(
        usageIndex: [String: ExtensionUsage],
        importedAt: Date,
        warnings: inout [String]
    ) throws -> [CompatibleExtension] {
        var extensions: [CompatibleExtension] = []

        let installationsURL = paths.claudeSupportRoot.appendingPathComponent("extensions-installations.json")
        if FileManager.default.fileExists(atPath: installationsURL.path) {
            let installations = try decode(ClaudeExtensionsInstallationsFile.self, from: installationsURL)
            let extensionsRoot = paths.claudeSupportRoot.appendingPathComponent("Claude Extensions", isDirectory: true)
            let settingsRoot = paths.claudeSupportRoot.appendingPathComponent("Claude Extensions Settings", isDirectory: true)
            let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path

            for record in installations.extensions.values.sorted(by: { $0.id < $1.id }) {
                guard let manifest = record.manifest else {
                    warnings.append("Claude extension \(record.id) was missing a manifest.")
                    continue
                }

                let displayName = manifest.displayName ?? manifest.name ?? record.id
                let extensionDirectory = extensionsRoot.appendingPathComponent(record.id, isDirectory: true)
                let manifestPath = extensionDirectory.appendingPathComponent("manifest.json")
                let settingsPath = settingsRoot.appendingPathComponent("\(record.id).json")
                let settings = (try? decode(ClaudeExtensionSettings.self, from: settingsPath))
                let aliases = [displayName, manifest.name, record.id].compactMap { $0 }
                let usage = matchedUsage(for: aliases, usageIndex: usageIndex)
                let tools = extensionTools(
                    declaredTools: manifest.tools ?? [],
                    usedToolNames: usage?.usedTools ?? []
                )

                let launchConfig = resolvedLaunchConfig(
                    config: manifest.server?.mcpConfig,
                    baseDirectory: extensionDirectory.path,
                    homeDirectory: homeDirectory
                )

                let notes: String
                if launchConfig.command == nil {
                    notes = "Imported from Claude Desktop, but the extension is missing a resolvable MCP launch command. Review before enabling execution."
                } else {
                    notes = "Imported from Claude Desktop extension storage with a normalized MCP launch config for Codex Cowork."
                }

                extensions.append(
                    CompatibleExtension(
                        id: StableIdentifier.uuid(for: "claude-extension:\(record.id)"),
                        displayName: displayName,
                        version: record.version ?? manifest.version,
                        sourceKind: .claudeDesktopExtension,
                        origin: ImportedDataOrigin(
                            system: "claude_desktop_extension",
                            identifier: record.id,
                            reference: manifestPath.path
                        ),
                        launchCommand: launchConfig.command,
                        launchArguments: launchConfig.arguments,
                        launchEnvironment: launchConfig.environment,
                        installPath: extensionDirectory.path,
                        manifestPath: manifestPath.path,
                        toolDescriptors: tools,
                        enabled: settings?.isEnabled ?? true,
                        inUse: usage != nil,
                        usageCount: usage?.sessionCount ?? 0,
                        compatibilityNotes: notes,
                        createdAt: parseISODate(record.installedAt) ?? importedAt,
                        updatedAt: importedAt
                    )
                )
            }
        }

        let configURL = paths.claudeSupportRoot.appendingPathComponent("claude_desktop_config.json")
        if FileManager.default.fileExists(atPath: configURL.path) {
            let config = try decode(ClaudeDesktopConfigFile.self, from: configURL)
            let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path

            for (name, server) in (config.mcpServers ?? [:]).sorted(by: { $0.key < $1.key }) {
                let usage = matchedUsage(for: [name], usageIndex: usageIndex)
                let launchConfig = resolvedLaunchConfig(
                    config: ClaudeExtensionMCPConfig(command: server.command, args: server.args, env: server.env),
                    baseDirectory: paths.claudeSupportRoot.path,
                    homeDirectory: homeDirectory
                )
                let tools = (usage?.usedTools ?? [])
                    .sorted()
                    .map {
                        CompatibleExtensionTool(
                            id: StableIdentifier.uuid(for: "claude-config-tool:\(name):\($0)"),
                            name: $0,
                            description: "Observed as enabled in Claude session metadata.",
                            wasUsed: true
                        )
                    }

                extensions.append(
                    CompatibleExtension(
                        id: StableIdentifier.uuid(for: "claude-config-server:\(name)"),
                        displayName: name,
                        sourceKind: .claudeDesktopConfigServer,
                        origin: ImportedDataOrigin(
                            system: "claude_desktop_config_server",
                            identifier: name,
                            reference: configURL.path
                        ),
                        launchCommand: launchConfig.command,
                        launchArguments: launchConfig.arguments,
                        launchEnvironment: launchConfig.environment,
                        manifestPath: configURL.path,
                        toolDescriptors: tools,
                        enabled: true,
                        inUse: usage != nil,
                        usageCount: usage?.sessionCount ?? 0,
                        compatibilityNotes: "Imported from claude_desktop_config.json as a compatible local MCP server entry.",
                        createdAt: importedAt,
                        updatedAt: importedAt
                    )
                )
            }
        }

        return extensions.sorted { lhs, rhs in
            if lhs.inUse == rhs.inUse {
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
            return lhs.inUse && !rhs.inUse
        }
    }

    func loadExtensionUsage(warnings: inout [String]) throws -> [String: ExtensionUsage] {
        let sessionsRoot = paths.claudeSupportRoot.appendingPathComponent("claude-code-sessions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sessionsRoot.path) else {
            return [:]
        }

        var usageByAlias: [String: ExtensionUsage] = [:]
        let enumerator = FileManager.default.enumerator(
            at: sessionsRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        while let item = enumerator?.nextObject() as? URL {
            guard item.pathExtension.lowercased() == "json" else {
                continue
            }

            do {
                let session = try decode(ClaudeCodeSession.self, from: item)
                let sessionDate = parseMillisecondsDate(session.lastActivityAt) ?? parseMillisecondsDate(session.createdAt)
                var labelsSeenInSession: Set<String> = []

                for (toolKey, isEnabled) in session.enabledMcpTools ?? [:] where isEnabled {
                    guard let parsedTool = parseLocalToolKey(toolKey) else {
                        continue
                    }

                    let alias = normalizeAlias(parsedTool.label)
                    var usage = usageByAlias[alias] ?? ExtensionUsage()
                    usage.usedTools.insert(parsedTool.toolName)
                    if labelsSeenInSession.insert(alias).inserted {
                        usage.sessionCount += 1
                    }
                    if let sessionDate {
                        usage.lastUsedAt = maxDate(usage.lastUsedAt, sessionDate)
                    }
                    usageByAlias[alias] = usage
                }
            } catch {
                warnings.append("Could not parse Claude session metadata at \(item.lastPathComponent).")
            }
        }

        return usageByAlias
    }

    func parseSkillFile(at url: URL) throws -> ClaudeSkillFile {
        let contents = try String(contentsOf: url, encoding: .utf8)
        let resourceValues = try url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let createdAt = resourceValues.creationDate ?? resourceValues.contentModificationDate ?? Date()

        let delimiter = "\n---\n"
        guard contents.hasPrefix("---\n"), let delimiterRange = contents.range(of: delimiter, options: [], range: contents.index(contents.startIndex, offsetBy: 4)..<contents.endIndex) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let frontMatter = String(contents[contents.index(contents.startIndex, offsetBy: 4)..<delimiterRange.lowerBound])
        let body = String(contents[delimiterRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)

        var fields: [String: String] = [:]
        for rawLine in frontMatter.split(separator: "\n") {
            guard let separator = rawLine.firstIndex(of: ":") else {
                continue
            }
            let key = String(rawLine[..<separator]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(rawLine[rawLine.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            fields[key] = value
        }

        guard let name = fields["name"], let description = fields["description"] else {
            throw CocoaError(.fileReadCorruptFile)
        }

        return ClaudeSkillFile(
            name: name,
            description: description,
            body: body,
            fileURL: url,
            createdAt: createdAt
        )
    }

    func parseCadence(from description: String) -> ParsedCadence {
        let cleaned = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = cleaned.lowercased()
        let timeZoneIdentifier = TimeZone.current.identifier

        if let match = firstMatch(in: cleaned, pattern: #"(?i)^daily\s+(\d{1,2}:\d{2})\s*(am|pm)"#),
           let timeText = match[safe: 1],
           let meridiem = match[safe: 2],
           let time = parseClock(timeText, meridiem: meridiem) {
            return ParsedCadence(
                cadence: .daily(hour: time.hour, minute: time.minute, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: []
            )
        }

        if let match = firstMatch(in: cleaned, pattern: #"(?i)^([a-z/]+)\s+(\d{1,2}:\d{2})\s*(am|pm)"#),
           let weekdayToken = match[safe: 1],
           let weekdays = parseWeekdays(weekdayToken),
           let timeText = match[safe: 2],
           let meridiem = match[safe: 3],
           let time = parseClock(timeText, meridiem: meridiem) {
            return ParsedCadence(
                cadence: .weekly(weekdays: weekdays, hour: time.hour, minute: time.minute, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: []
            )
        }

        if lowered.contains("first of month") {
            return ParsedCadence(
                cadence: .monthly(monthDays: [1], hour: 9, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task specified the first day of each month but not an exact time, so the import defaulted to 9:00 AM local time."]
            )
        }

        if lowered.contains("monday morning") {
            return ParsedCadence(
                cadence: .weekly(weekdays: [2], hour: 9, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task specified Monday morning without an exact time, so the import defaulted to 9:00 AM local time."]
            )
        }

        if lowered.contains("wednesday") && lowered.contains("session") {
            return ParsedCadence(
                cadence: .weekly(weekdays: [4], hour: 9, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task specified Wednesday without an exact time, so the import defaulted to 9:00 AM local time."]
            )
        }

        if lowered.hasPrefix("weekly") {
            return ParsedCadence(
                cadence: .weekly(weekdays: [2], hour: 9, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task was weekly but did not expose a day or time, so the import defaulted to Monday at 9:00 AM local time."]
            )
        }

        if lowered.contains("daily") && lowered.contains("evening") {
            return ParsedCadence(
                cadence: .daily(hour: 19, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task specified an evening run without an exact time, so the import defaulted to 7:00 PM local time."]
            )
        }

        if lowered.contains("daily") {
            return ParsedCadence(
                cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: timeZoneIdentifier),
                enabled: true,
                notes: ["Original Claude task was daily but did not expose an exact time, so the import defaulted to 9:00 AM local time."]
            )
        }

        if lowered.contains("every 3 days") {
            return ParsedCadence(
                cadence: .custom("Every 3 days"),
                enabled: false,
                notes: ["This Claude task uses an every-3-days cadence, which is not yet a native scheduler primitive in this app. It was imported in a disabled state for manual review."]
            )
        }

        if lowered.contains("on email from") || lowered.contains("triggered when a new email") {
            return ParsedCadence(
                cadence: .custom("Email-triggered workflow"),
                enabled: false,
                notes: ["This Claude task is event-driven rather than purely calendar-based, so it was imported in a disabled state pending trigger wiring."]
            )
        }

        return ParsedCadence(
            cadence: .custom(cleaned),
            enabled: false,
            notes: ["Claude did not expose a machine-readable calendar cadence for this task, so it was imported in a disabled state for manual review."]
        )
    }

    func makePermissionGrant(
        actionClass: ActionClass,
        scope: PermissionScope,
        identifier: String,
        reference: String,
        importedAt: Date
    ) -> PermissionGrant {
        PermissionGrant(
            id: StableIdentifier.uuid(for: identifier),
            actionClass: actionClass,
            scope: scope,
            approvalMode: .allowAlways,
            origin: ImportedDataOrigin(
                system: "claude_desktop_permission",
                identifier: identifier,
                reference: reference
            ),
            createdAt: importedAt,
            updatedAt: importedAt
        )
    }

    func resolvedLaunchConfig(
        config: ClaudeExtensionMCPConfig?,
        baseDirectory: String,
        homeDirectory: String
    ) -> (command: String?, arguments: [String], environment: [String: String]) {
        let command = config?.command.map {
            resolvePlaceholders(in: $0, baseDirectory: baseDirectory, homeDirectory: homeDirectory)
        }
        let arguments = (config?.args ?? []).map {
            resolvePlaceholders(in: $0, baseDirectory: baseDirectory, homeDirectory: homeDirectory)
        }
        let environment = Dictionary(uniqueKeysWithValues: (config?.env ?? [:]).map { key, value in
            (key, resolvePlaceholders(in: value, baseDirectory: baseDirectory, homeDirectory: homeDirectory))
        })
        return (command, arguments, environment)
    }

    func extensionTools(
        declaredTools: [ClaudeExtensionTool],
        usedToolNames: Set<String>
    ) -> [CompatibleExtensionTool] {
        if !declaredTools.isEmpty {
            return declaredTools.map { tool in
                CompatibleExtensionTool(
                    id: StableIdentifier.uuid(for: "claude-extension-tool:\(tool.name)"),
                    name: tool.name,
                    description: tool.description ?? "Imported from Claude Desktop extension manifest.",
                    wasUsed: usedToolNames.contains(tool.name)
                )
            }
        }

        return usedToolNames.sorted().map { toolName in
            CompatibleExtensionTool(
                id: StableIdentifier.uuid(for: "claude-observed-tool:\(toolName)"),
                name: toolName,
                description: "Observed as enabled in Claude session metadata.",
                wasUsed: true
            )
        }
    }

    func matchedUsage(for candidates: [String], usageIndex: [String: ExtensionUsage]) -> ExtensionUsage? {
        for candidate in candidates {
            if let usage = usageIndex[normalizeAlias(candidate)] {
                return usage
            }
        }
        return nil
    }

    func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        return try decoder.decode(type, from: data)
    }
}

private func resolvePlaceholders(in value: String, baseDirectory: String, homeDirectory: String) -> String {
    value
        .replacingOccurrences(of: "${__dirname}", with: baseDirectory)
        .replacingOccurrences(of: "${HOME}", with: homeDirectory)
        .replacingOccurrences(of: "${/}", with: "/")
}

private func parseLocalToolKey(_ key: String) -> (label: String, toolName: String)? {
    guard key.hasPrefix("local:") else {
        return nil
    }

    let remainder = String(key.dropFirst("local:".count))
    guard let separator = remainder.lastIndex(of: ":") else {
        return nil
    }

    let label = String(remainder[..<separator])
    let toolName = String(remainder[remainder.index(after: separator)...])
    guard !label.isEmpty, !toolName.isEmpty else {
        return nil
    }
    return (label, toolName)
}

private func parseISODate(_ value: String?) -> Date? {
    guard let value else {
        return nil
    }

    let formatterWithFractionalSeconds = ISO8601DateFormatter()
    formatterWithFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatterWithFractionalSeconds.date(from: value) {
        return date
    }

    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
}

private func parseMillisecondsDate(_ value: Double?) -> Date? {
    guard let value else {
        return nil
    }
    let seconds = value > 10_000_000_000 ? value / 1_000 : value
    return Date(timeIntervalSince1970: seconds)
}

private func fileExcerpt(at url: URL, limit: Int) throws -> String {
    let contents = try String(contentsOf: url, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !contents.isEmpty else {
        return "Imported from Claude Desktop project files."
    }
    return String(contents.prefix(limit))
}

private func joinedText(_ components: [String?], separator: String) -> String {
    components.compactMap { value in
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
    .joined(separator: separator)
}

private func normalizeAlias(_ text: String) -> String {
    text
        .lowercased()
        .unicodeScalars
        .filter { CharacterSet.alphanumerics.contains($0) }
        .map(String.init)
        .joined()
}

private func maxDate(_ lhs: Date?, _ rhs: Date) -> Date {
    guard let lhs else {
        return rhs
    }
    return max(lhs, rhs)
}

private func deduplicate(_ grants: [PermissionGrant]) -> [PermissionGrant] {
    var deduplicated: [UUID: PermissionGrant] = [:]
    for grant in grants {
        deduplicated[grant.id] = grant
    }
    return deduplicated.values.sorted { lhs, rhs in
        if lhs.updatedAt == rhs.updatedAt {
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return lhs.updatedAt > rhs.updatedAt
    }
}

private func firstMatch(in text: String, pattern: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        return nil
    }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    guard let match = regex.firstMatch(in: text, range: range) else {
        return nil
    }

    return (0..<match.numberOfRanges).compactMap { index in
        guard let range = Range(match.range(at: index), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

private func parseClock(_ text: String, meridiem: String) -> (hour: Int, minute: Int)? {
    let parts = text.split(separator: ":")
    guard
        parts.count == 2,
        let rawHour = Int(parts[0]),
        let minute = Int(parts[1]),
        (0...59).contains(minute)
    else {
        return nil
    }

    let normalizedMeridiem = meridiem.lowercased()
    guard (1...12).contains(rawHour) else {
        return nil
    }

    var hour = rawHour % 12
    if normalizedMeridiem == "pm" {
        hour += 12
    }
    return (hour, minute)
}

private func parseWeekdays(_ token: String) -> [Int]? {
    let mapping: [String: Int] = [
        "sun": 1, "sunday": 1,
        "mon": 2, "monday": 2,
        "tue": 3, "tues": 3, "tuesday": 3,
        "wed": 4, "wednesday": 4,
        "thu": 5, "thur": 5, "thurs": 5, "thursday": 5,
        "fri": 6, "friday": 6,
        "sat": 7, "saturday": 7,
    ]

    let parts = token.split(separator: "/").map { String($0).lowercased() }
    let weekdays = parts.compactMap { mapping[$0] }
    guard weekdays.count == parts.count, !weekdays.isEmpty else {
        return nil
    }
    return weekdays.sorted()
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
