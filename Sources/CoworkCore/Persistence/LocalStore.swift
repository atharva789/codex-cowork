import Foundation
import SQLite3

public actor LocalStore {
    private let database: SQLiteDatabase
    private let artifactsRoot: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(rootURL: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true, attributes: nil)

        let databaseURL = rootURL.appendingPathComponent("cowork.sqlite")
        let artifactsRoot = rootURL.appendingPathComponent("Artifacts", isDirectory: true)
        try fileManager.createDirectory(at: artifactsRoot, withIntermediateDirectories: true, attributes: nil)

        self.database = try SQLiteDatabase(url: databaseURL)
        self.artifactsRoot = artifactsRoot

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        self.decoder = decoder

        try Self.migrate(database: database)
    }

    public func save(project: Project) throws {
        let payload = try encode(project)
        try database.withStatement(
            """
            INSERT INTO projects (id, updated_at, payload)
            VALUES (?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(project.id.uuidString, at: 1, in: statement)
            try bindDouble(project.updatedAt.timeIntervalSince1970, at: 2, in: statement)
            try bindText(payload, at: 3, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func save(appConfiguration: AppConfiguration) throws {
        let payload = try encode(appConfiguration)
        try database.withStatement(
            """
            INSERT INTO app_configuration (configuration_key, updated_at, payload)
            VALUES ('singleton', ?, ?)
            ON CONFLICT(configuration_key) DO UPDATE SET
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindDouble(appConfiguration.updatedAt.timeIntervalSince1970, at: 1, in: statement)
            try bindText(payload, at: 2, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func appConfiguration() throws -> AppConfiguration {
        let configurations: [AppConfiguration] = try fetchRows(
            sql: "SELECT payload FROM app_configuration WHERE configuration_key = 'singleton' LIMIT 1;"
        )
        return configurations.first ?? AppConfiguration()
    }

    public func projects() throws -> [Project] {
        try fetchRows(
            sql: "SELECT payload FROM projects ORDER BY updated_at DESC;"
        )
    }

    public func save(taskSpec: TaskSpec) throws {
        let payload = try encode(taskSpec)
        try database.withStatement(
            """
            INSERT INTO task_specs (id, project_id, created_at, payload)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                project_id = excluded.project_id,
                created_at = excluded.created_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(taskSpec.id.uuidString, at: 1, in: statement)
            try bindText(taskSpec.projectID.uuidString, at: 2, in: statement)
            try bindDouble(taskSpec.createdAt.timeIntervalSince1970, at: 3, in: statement)
            try bindText(payload, at: 4, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func taskSpecs(projectID: UUID? = nil) throws -> [TaskSpec] {
        if let projectID {
            return try database.withStatement(
                """
                SELECT payload
                FROM task_specs
                WHERE project_id = ?
                ORDER BY created_at DESC;
                """,
                bind: { statement in
                    try bindText(projectID.uuidString, at: 1, in: statement)
                },
                body: { statement in
                    try decodeRows(from: statement)
                }
            )
        }

        return try fetchRows(
            sql: "SELECT payload FROM task_specs ORDER BY created_at DESC;"
        )
    }

    public func save(run: TaskRun) throws {
        let payload = try encode(run)
        try database.withStatement(
            """
            INSERT INTO task_runs (id, task_spec_id, scheduled_task_id, state, updated_at, payload)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                state = excluded.state,
                scheduled_task_id = excluded.scheduled_task_id,
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(run.id.uuidString, at: 1, in: statement)
            try bindText(run.taskSpecID.uuidString, at: 2, in: statement)
            try bindText(run.scheduledTaskID?.uuidString, at: 3, in: statement)
            try bindText(run.state.rawValue, at: 4, in: statement)
            try bindDouble(run.updatedAt.timeIntervalSince1970, at: 5, in: statement)
            try bindText(payload, at: 6, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func runs(states: [RunState]? = nil) throws -> [TaskRun] {
        if let states, !states.isEmpty {
            let placeholders = Array(repeating: "?", count: states.count).joined(separator: ", ")
            return try database.withStatement(
                "SELECT payload FROM task_runs WHERE state IN (\(placeholders)) ORDER BY updated_at DESC;",
                bind: { statement in
                    for (offset, state) in states.enumerated() {
                        try bindText(state.rawValue, at: Int32(offset + 1), in: statement)
                    }
                },
                body: { statement in
                    try decodeRows(from: statement)
                }
            )
        }

        return try fetchRows(
            sql: "SELECT payload FROM task_runs ORDER BY updated_at DESC;"
        )
    }

    public func save(permissionGrant: PermissionGrant) throws {
        let payload = try encode(permissionGrant)
        try database.withStatement(
            """
            INSERT INTO permission_grants (id, action_class, scope_type, scope_value, mode, updated_at, payload)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                action_class = excluded.action_class,
                scope_type = excluded.scope_type,
                scope_value = excluded.scope_value,
                mode = excluded.mode,
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(permissionGrant.id.uuidString, at: 1, in: statement)
            try bindText(permissionGrant.actionClass.rawValue, at: 2, in: statement)
            try bindText(permissionGrant.scope.type.rawValue, at: 3, in: statement)
            try bindText(permissionGrant.scope.value, at: 4, in: statement)
            try bindText(permissionGrant.approvalMode.rawValue, at: 5, in: statement)
            try bindDouble(permissionGrant.updatedAt.timeIntervalSince1970, at: 6, in: statement)
            try bindText(payload, at: 7, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func permissionGrants() throws -> [PermissionGrant] {
        try fetchRows(
            sql: "SELECT payload FROM permission_grants ORDER BY updated_at DESC;"
        )
    }

    public func save(scheduledTask: ScheduledTask) throws {
        let payload = try encode(scheduledTask)
        try database.withStatement(
            """
            INSERT INTO scheduled_tasks (id, next_fire_at, enabled, updated_at, payload)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                next_fire_at = excluded.next_fire_at,
                enabled = excluded.enabled,
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(scheduledTask.id.uuidString, at: 1, in: statement)
            try bindDouble(scheduledTask.nextFireAt?.timeIntervalSince1970, at: 2, in: statement)
            try bindInt(scheduledTask.enabled ? 1 : 0, at: 3, in: statement)
            try bindDouble(scheduledTask.updatedAt.timeIntervalSince1970, at: 4, in: statement)
            try bindText(payload, at: 5, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func scheduledTasks() throws -> [ScheduledTask] {
        try fetchRows(
            sql: "SELECT payload FROM scheduled_tasks ORDER BY updated_at DESC;"
        )
    }

    public func dueScheduledTasks(asOf timestamp: Date) throws -> [ScheduledTask] {
        try database.withStatement(
            """
            SELECT payload
            FROM scheduled_tasks
            WHERE enabled = 1
              AND next_fire_at IS NOT NULL
              AND next_fire_at <= ?
            ORDER BY next_fire_at ASC;
            """,
            bind: { statement in
                try bindDouble(timestamp.timeIntervalSince1970, at: 1, in: statement)
            },
            body: { statement in
                try decodeRows(from: statement)
            }
        )
    }

    public func append(event: AgentEvent) throws {
        let payload = try encode(event)
        try database.withStatement(
            """
            INSERT INTO agent_events (id, timestamp, kind, project_id, run_id, payload)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                timestamp = excluded.timestamp,
                kind = excluded.kind,
                project_id = excluded.project_id,
                run_id = excluded.run_id,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(event.id.uuidString, at: 1, in: statement)
            try bindDouble(event.timestamp.timeIntervalSince1970, at: 2, in: statement)
            try bindText(event.kind.rawValue, at: 3, in: statement)
            try bindText(event.projectID?.uuidString, at: 4, in: statement)
            try bindText(event.runID?.uuidString, at: 5, in: statement)
            try bindText(payload, at: 6, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func replaceCompatibleExtensions(with extensions: [CompatibleExtension]) throws {
        try database.execute("DELETE FROM compatible_extensions;")
        for compatibleExtension in extensions {
            try save(compatibleExtension: compatibleExtension)
        }
    }

    public func save(compatibleExtension: CompatibleExtension) throws {
        let payload = try encode(compatibleExtension)
        try database.withStatement(
            """
            INSERT INTO compatible_extensions (id, source_kind, enabled, in_use, updated_at, payload)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                source_kind = excluded.source_kind,
                enabled = excluded.enabled,
                in_use = excluded.in_use,
                updated_at = excluded.updated_at,
                payload = excluded.payload;
            """
        ) { statement in
            try bindText(compatibleExtension.id.uuidString, at: 1, in: statement)
            try bindText(compatibleExtension.sourceKind.rawValue, at: 2, in: statement)
            try bindInt(compatibleExtension.enabled ? 1 : 0, at: 3, in: statement)
            try bindInt(compatibleExtension.inUse ? 1 : 0, at: 4, in: statement)
            try bindDouble(compatibleExtension.updatedAt.timeIntervalSince1970, at: 5, in: statement)
            try bindText(payload, at: 6, in: statement)
        } body: { statement in
            _ = try database.step(statement)
        }
    }

    public func compatibleExtensions() throws -> [CompatibleExtension] {
        try fetchRows(
            sql: "SELECT payload FROM compatible_extensions ORDER BY in_use DESC, enabled DESC, updated_at DESC;"
        )
    }

    public func recentEvents(limit: Int = 100) throws -> [AgentEvent] {
        try database.withStatement(
            "SELECT payload FROM agent_events ORDER BY timestamp DESC LIMIT ?;",
            bind: { statement in
                try bindInt(Int32(limit), at: 1, in: statement)
            },
            body: { statement in
                try decodeRows(from: statement)
            }
        )
    }

    public func artifactDirectory(for runID: UUID) throws -> URL {
        let directory = artifactsRoot.appendingPathComponent(runID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }

    public func seedDemoDataIfNeeded() throws {
        if try !projects().isEmpty {
            return
        }

        let project = Project(
            name: "Native OpenAI Cowork Desktop",
            instructions: "Build a local-first macOS agent with scheduled runs, full local tool access, browser automation, and computer use.",
            bookmarks: [
                WorkspaceBookmark(displayPath: "~/Library/Application Support/CodexCowork", isSecurityScoped: true),
            ],
            memorySummary: "Typed-tools-first routing. Durable run history. Persisted schedule semantics instead of in-memory timers.",
            browserGrants: [
                BrowserGrant(domain: "developers.openai.com"),
                BrowserGrant(domain: "platform.openai.com"),
            ]
        )
        try save(project: project)

        let taskSpec = TaskSpec(
            objective: "Draft the Phase 2 scheduler/power helper implementation plan.",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileWrite, .shellExec, .git, .reasoning],
            disallowedActions: [.network],
            outputContract: "Return a concise implementation plan and any blocking assumptions.",
            rollbackPreference: .gitAware
        )
        try save(taskSpec: taskSpec)

        let scheduler = SchedulerEngine()
        let scheduledTask = ScheduledTask(
            name: "Morning architecture checkpoint",
            taskSpec: taskSpec,
            cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: "America/New_York"),
            powerPolicy: .wakeOnAC,
            wakeLeadTime: 120,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 1800,
            idempotencyKey: "architecture-checkpoint",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 2,
            nextFireAt: nil
        )
        var scheduledTaskWithFireDate = scheduledTask
        scheduledTaskWithFireDate.nextFireAt = scheduler.nextFireDate(for: scheduledTaskWithFireDate, after: Date())
        try save(scheduledTask: scheduledTaskWithFireDate)

        var run = TaskRun(taskSpecID: taskSpec.id, scheduledTaskID: scheduledTaskWithFireDate.id)
        try run.transition(to: .planning, summary: "Scheduler design requested for the morning checkpoint run.")
        try save(run: run)

        try append(
            event: AgentEvent(
                kind: .projectUpdated,
                message: "Seeded the initial local-first project configuration.",
                projectID: project.id
            )
        )
        try append(
            event: AgentEvent(
                kind: .scheduledRunQueued,
                message: "Queued the first persisted daily schedule occurrence.",
                projectID: project.id,
                metadata: [
                    "task": scheduledTaskWithFireDate.name,
                    "next_fire_at": scheduledTaskWithFireDate.nextFireAt?.description ?? "nil",
                ]
            )
        )
        try append(
            event: AgentEvent(
                kind: .runStateChanged,
                message: "Run moved into planning with dual-mode autonomy.",
                projectID: project.id,
                runID: run.id
            )
        )
    }

    private static func migrate(database: SQLiteDatabase) throws {
        try database.execute(
            """
            CREATE TABLE IF NOT EXISTS projects (
                id TEXT PRIMARY KEY,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS app_configuration (
                configuration_key TEXT PRIMARY KEY,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS task_specs (
                id TEXT PRIMARY KEY,
                project_id TEXT NOT NULL,
                created_at REAL NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_task_specs_project_id_created_at ON task_specs(project_id, created_at DESC);

            CREATE TABLE IF NOT EXISTS task_runs (
                id TEXT PRIMARY KEY,
                task_spec_id TEXT NOT NULL,
                scheduled_task_id TEXT,
                state TEXT NOT NULL,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_task_runs_state_updated_at ON task_runs(state, updated_at DESC);

            CREATE TABLE IF NOT EXISTS permission_grants (
                id TEXT PRIMARY KEY,
                action_class TEXT NOT NULL,
                scope_type TEXT NOT NULL,
                scope_value TEXT,
                mode TEXT NOT NULL,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_permission_grants_scope ON permission_grants(scope_type, scope_value);

            CREATE TABLE IF NOT EXISTS scheduled_tasks (
                id TEXT PRIMARY KEY,
                next_fire_at REAL,
                enabled INTEGER NOT NULL,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_scheduled_tasks_next_fire_at ON scheduled_tasks(enabled, next_fire_at);

            CREATE TABLE IF NOT EXISTS agent_events (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                kind TEXT NOT NULL,
                project_id TEXT,
                run_id TEXT,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_agent_events_timestamp ON agent_events(timestamp DESC);

            CREATE TABLE IF NOT EXISTS compatible_extensions (
                id TEXT PRIMARY KEY,
                source_kind TEXT NOT NULL,
                enabled INTEGER NOT NULL,
                in_use INTEGER NOT NULL,
                updated_at REAL NOT NULL,
                payload TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_compatible_extensions_usage ON compatible_extensions(in_use DESC, enabled DESC, updated_at DESC);
            """
        )
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        guard let text = String(data: data, encoding: .utf8) else {
            throw SQLiteStoreError.decodePayload(message: "Could not encode UTF-8 payload.")
        }
        return text
    }

    private func fetchRows<T: Decodable>(sql: String) throws -> [T] {
        try database.withStatement(sql) { statement in
            try decodeRows(from: statement)
        }
    }

    private func decodeRows<T: Decodable>(from statement: OpaquePointer?) throws -> [T] {
        var rows: [T] = []
        while try database.step(statement) == SQLITE_ROW {
            guard let payload = textColumn(statement, index: 0) else {
                throw SQLiteStoreError.missingColumn(name: "payload")
            }
            let data = Data(payload.utf8)
            rows.append(try decoder.decode(T.self, from: data))
        }
        return rows
    }
}
