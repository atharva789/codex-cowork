import CoworkCore
import Foundation
import XCTest

final class ClaudeLocalStorageTranscriptParserTests: XCTestCase {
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

    func testCollectRecoversScheduleMessagesFromIndexedDBBlob() throws {
        let supportRoot = rootURL.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        let blobFile = supportRoot
            .appendingPathComponent("IndexedDB/https_claude.ai_0.indexeddb.blob/1/87", isDirectory: true)
            .appendingPathComponent("87aa")
        try FileManager.default.createDirectory(at: blobFile.deletingLastPathComponent(), withIntermediateDirectories: true)

        let fixture = """
        Cowork daily monitor
        Used gws-multiplugin integration
        Sending escalation emails + daily summary now.
        Run complete. Here's what happened:
        """
        try Data(fixture.utf8).write(to: blobFile)

        let project = Project(
            name: "LLM & ML Research — 2026/7 Hiring Dashboard",
            instructions: "Imported research workflow.",
            memorySummary: "Tracks Vipin Chaudhary research."
        )
        let taskSpec = TaskSpec(
            objective: "Daily accountability: file-mod tracking, escalation emails, and research follow-up.",
            projectID: project.id,
            autonomyMode: .autonomous,
            allowedTools: ToolKind.allCases,
            disallowedActions: [],
            outputContract: "Summarize the run.",
            rollbackPreference: .gitAware
        )
        let scheduledTask = ScheduledTask(
            name: "cowork-daily-monitor",
            taskSpec: taskSpec,
            cadence: .daily(hour: 20, minute: 0, timeZoneIdentifier: "America/New_York"),
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 1800,
            idempotencyKey: "cowork-daily-monitor",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            enabled: true,
            sourceDescription: "Daily monitor for research and escalation workflows."
        )

        let parser = ClaudeLocalStorageTranscriptParser(
            paths: ClaudeCoworkImportPaths(
                claudeDocumentsRoot: rootURL.appendingPathComponent("Documents/Claude", isDirectory: true),
                claudeSupportRoot: supportRoot,
                connectorDatabaseURL: rootURL.appendingPathComponent(".cc-connector/monitor.db")
            )
        )

        let archive = try parser.collect(projects: [project], scheduledTasks: [scheduledTask])
        let messages = try XCTUnwrap(archive.scheduleMessages[scheduledTask.id])

        XCTAssertFalse(messages.isEmpty)
        XCTAssertTrue(messages.contains { $0.text.contains("Sending escalation emails + daily summary now.") })
    }

    func testCollectRecoversStructuredClaudeAuditSessions() throws {
        let supportRoot = rootURL.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        let sessionRoot = supportRoot
            .appendingPathComponent("local-agent-mode-sessions/space/project", isDirectory: true)
        let sessionJSON = sessionRoot.appendingPathComponent("local_12345678-1234-1234-1234-123456789abc.json")
        let auditRoot = sessionRoot.appendingPathComponent("local_12345678-1234-1234-1234-123456789abc", isDirectory: true)
        let auditJSONL = auditRoot.appendingPathComponent("audit.jsonl")
        try FileManager.default.createDirectory(at: auditRoot, withIntermediateDirectories: true)

        let sessionFixture = """
        {
          "sessionId": "local_12345678-1234-1234-1234-123456789abc",
          "scheduledTaskId": "cowork-daily-monitor",
          "title": "Cowork daily monitor",
          "processName": "daily-monitor-process",
          "createdAt": 1776434184575,
          "lastActivityAt": 1776434784575,
          "initialMessage": "<scheduled-task name=\\"cowork-daily-monitor\\">\\nYou are tracking daily accountability and escalation work.\\n</scheduled-task>"
        }
        """
        try sessionFixture.write(to: sessionJSON, atomically: true, encoding: .utf8)

        let auditLines = [
            #"{"type":"user","message":{"role":"user","content":"<scheduled-task name=\"cowork-daily-monitor\">\nYou are tracking daily accountability and escalation work.\n</scheduled-task>"},"_audit_timestamp":"2026-04-17T13:56:28.661Z"}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","name":"mcp__gws-multiplugin__gmail_send"},{"type":"text","text":"Daily summary sent via personal account. State updated."}]},"_audit_timestamp":"2026-04-17T13:57:29.000Z"}"#
        ].joined(separator: "\n")
        try auditLines.write(to: auditJSONL, atomically: true, encoding: .utf8)

        let project = Project(
            name: "LLM & ML Research — 2026/7 Hiring Dashboard",
            instructions: "Imported research workflow.",
            memorySummary: "Tracks Vipin Chaudhary research."
        )
        let taskSpec = TaskSpec(
            objective: "Daily accountability: file-mod tracking, escalation emails, and research follow-up.",
            projectID: project.id,
            autonomyMode: .autonomous,
            allowedTools: ToolKind.allCases,
            disallowedActions: [],
            outputContract: "Summarize the run.",
            rollbackPreference: .gitAware
        )
        let scheduledTask = ScheduledTask(
            name: "cowork-daily-monitor",
            taskSpec: taskSpec,
            cadence: .daily(hour: 20, minute: 0, timeZoneIdentifier: "America/New_York"),
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 1800,
            idempotencyKey: "cowork-daily-monitor",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            enabled: true,
            sourceDescription: "Daily monitor for research and escalation workflows."
        )

        let parser = ClaudeLocalStorageTranscriptParser(
            paths: ClaudeCoworkImportPaths(
                claudeDocumentsRoot: rootURL.appendingPathComponent("Documents/Claude", isDirectory: true),
                claudeSupportRoot: supportRoot,
                connectorDatabaseURL: rootURL.appendingPathComponent(".cc-connector/monitor.db")
            )
        )

        let archive = try parser.collect(projects: [project], scheduledTasks: [scheduledTask])
        let sessions = try XCTUnwrap(archive.scheduleSessions[scheduledTask.id])
        let messages = try XCTUnwrap(archive.scheduleMessages[scheduledTask.id])

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].title, "Cowork Daily Monitor")
        XCTAssertTrue(messages.contains { $0.text.contains("Daily summary sent via personal account. State updated.") })
        XCTAssertTrue(messages.contains { $0.text.contains("Used Gws Multiplugin integration") })
    }
}
