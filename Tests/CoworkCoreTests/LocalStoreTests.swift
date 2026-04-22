import CoworkCore
import Foundation
import XCTest

final class LocalStoreTests: XCTestCase {
    private var rootURL: URL!

    override func setUp() {
        super.setUp()
        rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: rootURL)
        rootURL = nil
        super.tearDown()
    }

    func testPersistsProjectTaskSpecRunAndEvents() async throws {
        let store = try LocalStore(rootURL: rootURL)
        let project = Project(
            name: "Native OpenAI Cowork Desktop",
            instructions: "Build the local-first foundations.",
            createdAt: date("2026-04-21T12:00:00Z"),
            updatedAt: date("2026-04-21T12:00:00Z")
        )
        let taskSpec = TaskSpec(
            objective: "Implement the scheduler.",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileWrite, .shellExec],
            disallowedActions: [],
            systemInstructions: "Prefer a persisted calendar scheduler over timer loops.",
            outputContract: "Return working scheduler code.",
            preferredModelName: "GPT-5.4",
            requestedMode: "Edit",
            rollbackPreference: .gitAware,
            createdAt: date("2026-04-21T12:00:00Z")
        )
        let schedule = ScheduledTask(
            name: "Morning scheduler sync",
            taskSpec: taskSpec,
            cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: "UTC"),
            powerPolicy: .wakeOnAC,
            wakeLeadTime: 120,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 900,
            idempotencyKey: "scheduler-sync",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 2,
            nextFireAt: date("2026-04-22T09:00:00Z"),
            createdAt: date("2026-04-21T12:00:00Z"),
            updatedAt: date("2026-04-21T12:05:00Z")
        )
        var run = TaskRun(
            taskSpecID: taskSpec.id,
            scheduledTaskID: schedule.id,
            threadID: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"),
            createdAt: date("2026-04-21T12:06:00Z"),
            updatedAt: date("2026-04-21T12:06:00Z")
        )
        try run.transition(to: .planning, at: date("2026-04-21T12:07:00Z"), summary: "Planning the scheduler build.")
        let grant = PermissionGrant(
            actionClass: .shellExec,
            scope: .path("/Users/test/project"),
            approvalMode: .allowAlways,
            createdAt: date("2026-04-21T12:08:00Z"),
            updatedAt: date("2026-04-21T12:08:00Z")
        )
        let event = AgentEvent(
            kind: .runStateChanged,
            message: "Run moved into planning.",
            projectID: project.id,
            runID: run.id,
            timestamp: date("2026-04-21T12:09:00Z")
        )

        try await store.save(project: project)
        try await store.save(taskSpec: taskSpec)
        try await store.save(scheduledTask: schedule)
        try await store.save(run: run)
        try await store.save(permissionGrant: grant)
        try await store.append(event: event)

        let loadedProjects = try await store.projects()
        let loadedTaskSpecs = try await store.taskSpecs(projectID: project.id)
        let loadedSchedules = try await store.scheduledTasks()
        let loadedRuns = try await store.runs()
        let loadedGrants = try await store.permissionGrants()
        let loadedEvents = try await store.recentEvents()

        XCTAssertEqual(loadedProjects, [project])
        XCTAssertEqual(loadedTaskSpecs, [taskSpec])
        XCTAssertEqual(loadedSchedules, [schedule])
        XCTAssertEqual(loadedRuns, [run])
        XCTAssertEqual(loadedGrants, [grant])
        XCTAssertEqual(loadedEvents, [event])
    }

    func testPersistsAppConfiguration() async throws {
        let store = try LocalStore(rootURL: rootURL)
        let configuration = AppConfiguration(
            generalSystemInstructions: "Always verify external side effects before claiming completion.",
            preferredRuntime: "codex_cli",
            createdAt: date("2026-04-21T13:00:00Z"),
            updatedAt: date("2026-04-21T13:05:00Z")
        )

        try await store.save(appConfiguration: configuration)
        let loadedConfiguration = try await store.appConfiguration()

        XCTAssertEqual(loadedConfiguration, configuration)
    }

    func testDueScheduledTasksFiltersByNextFireDateAndArtifactDirectoryIsCreated() async throws {
        let store = try LocalStore(rootURL: rootURL)
        let project = Project(name: "Project", instructions: "Instructions")
        let taskSpec = TaskSpec(
            objective: "Objective",
            projectID: project.id,
            autonomyMode: .autonomous,
            allowedTools: [.fileRead],
            disallowedActions: [],
            outputContract: "Contract",
            rollbackPreference: .none,
            createdAt: date("2026-04-21T07:50:00Z")
        )
        let dueTask = ScheduledTask(
            name: "Due",
            taskSpec: taskSpec,
            cadence: .daily(hour: 8, minute: 0, timeZoneIdentifier: "UTC"),
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(),
            maxRuntime: 600,
            idempotencyKey: "due",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            nextFireAt: date("2026-04-21T08:00:00Z"),
            createdAt: date("2026-04-21T07:51:00Z"),
            updatedAt: date("2026-04-21T07:51:00Z")
        )
        let futureTask = ScheduledTask(
            name: "Future",
            taskSpec: taskSpec,
            cadence: .daily(hour: 12, minute: 0, timeZoneIdentifier: "UTC"),
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(),
            maxRuntime: 600,
            idempotencyKey: "future",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            nextFireAt: date("2026-04-21T12:00:00Z"),
            createdAt: date("2026-04-21T07:52:00Z"),
            updatedAt: date("2026-04-21T07:52:00Z")
        )

        try await store.save(scheduledTask: dueTask)
        try await store.save(scheduledTask: futureTask)

        let dueTasks = try await store.dueScheduledTasks(asOf: date("2026-04-21T09:00:00Z"))
        let artifactDirectory = try await store.artifactDirectory(for: UUID())

        XCTAssertEqual(dueTasks, [dueTask])
        XCTAssertTrue(FileManager.default.fileExists(atPath: artifactDirectory.path))
    }

    func testPersistsCompatibleExtensions() async throws {
        let store = try LocalStore(rootURL: rootURL)
        let compatibleExtension = CompatibleExtension(
            displayName: "Demo Extension",
            version: "1.0.0",
            sourceKind: .claudeDesktopExtension,
            origin: ImportedDataOrigin(system: "claude_desktop_extension", identifier: "ant.example.demo"),
            launchCommand: "node",
            launchArguments: ["/tmp/demo/server.js"],
            launchEnvironment: ["HOME": "/Users/test"],
            installPath: "/tmp/demo",
            manifestPath: "/tmp/demo/manifest.json",
            toolDescriptors: [
                CompatibleExtensionTool(name: "read_sheet", description: "Read a spreadsheet", wasUsed: true),
            ],
            enabled: true,
            inUse: true,
            usageCount: 2,
            compatibilityNotes: "Imported from Claude Desktop.",
            createdAt: date("2026-04-21T12:10:00Z"),
            updatedAt: date("2026-04-21T12:10:00Z")
        )

        try await store.replaceCompatibleExtensions(with: [compatibleExtension])
        let loadedExtensions = try await store.compatibleExtensions()

        XCTAssertEqual(loadedExtensions, [compatibleExtension])
    }
}
