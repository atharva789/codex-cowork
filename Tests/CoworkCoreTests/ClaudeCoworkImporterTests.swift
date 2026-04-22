import CoworkCore
import Foundation
import SQLite3
import XCTest

final class ClaudeCoworkImporterTests: XCTestCase {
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

    func testCollectImportsProjectsSchedulesExtensionsAndPermissions() throws {
        let paths = try makeFixture()
        let importer = ClaudeCoworkImporter(paths: paths)

        let imported = try importer.collect(now: date("2026-04-21T12:00:00Z"))

        XCTAssertEqual(imported.summary.projectsImported, 3)
        XCTAssertEqual(imported.summary.schedulesImported, 1)
        XCTAssertEqual(imported.summary.extensionsImported, 2)
        XCTAssertEqual(imported.summary.permissionsImported, 5)

        let schedule = try XCTUnwrap(imported.scheduledTasks.first)
        XCTAssertEqual(schedule.name, "cc-trend-digest")
        XCTAssertEqual(schedule.cadence.kind, .daily)
        XCTAssertEqual(schedule.cadence.hour, 7)
        XCTAssertEqual(schedule.cadence.minute, 0)
        XCTAssertTrue(schedule.enabled)

        let scheduleProject = try XCTUnwrap(imported.projects.first { $0.id == schedule.taskSpec.projectID })
        XCTAssertEqual(scheduleProject.name, "CC Labs Outreach")
        XCTAssertTrue(scheduleProject.scheduleIDs.contains(schedule.id))

        let extensionRecord = try XCTUnwrap(imported.compatibleExtensions.first { $0.displayName == "Demo Extension" })
        XCTAssertEqual(extensionRecord.launchCommand, "node")
        XCTAssertTrue(extensionRecord.launchArguments.first?.contains("Claude Extensions/ant.example.demo/server/index.js") == true)
        XCTAssertTrue(extensionRecord.inUse)
        XCTAssertEqual(extensionRecord.usageCount, 1)
        XCTAssertEqual(extensionRecord.toolDescriptors.count, 1)
        XCTAssertTrue(extensionRecord.toolDescriptors[0].wasUsed)

        let configServer = try XCTUnwrap(imported.compatibleExtensions.first { $0.displayName == "claude-code-connector" })
        XCTAssertTrue(configServer.inUse)
        XCTAssertEqual(configServer.toolDescriptors.map(\.name), ["schedule_list"])
    }

    func testCollectImportsEventDrivenSchedulesAsDisabledCustomTasks() throws {
        let documentsRoot = rootURL.appendingPathComponent("Documents/Claude", isDirectory: true)
        let supportRoot = rootURL.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        let scheduleURL = documentsRoot
            .appendingPathComponent("Scheduled/cisco-outshift-interview-prep", isDirectory: true)
            .appendingPathComponent("SKILL.md")

        try createDirectory(scheduleURL.deletingLastPathComponent())
        try createDirectory(supportRoot)
        try write(
            """
            ---
            name: cisco-outshift-interview-prep
            description: On email from Shubha Pant about Cisco Outshift, generate tailored interview prep and draft a response.
            ---

            Trigger on recruiter email arrival.
            """,
            to: scheduleURL
        )

        let importer = ClaudeCoworkImporter(
            paths: ClaudeCoworkImportPaths(
                claudeDocumentsRoot: documentsRoot,
                claudeSupportRoot: supportRoot,
                connectorDatabaseURL: rootURL.appendingPathComponent(".cc-connector/monitor.db")
            )
        )

        let imported = try importer.collect(now: date("2026-04-21T12:00:00Z"))
        let schedule = try XCTUnwrap(imported.scheduledTasks.first)

        XCTAssertEqual(schedule.cadence.kind, .custom)
        XCTAssertFalse(schedule.enabled)
        XCTAssertNil(schedule.nextFireAt)
        XCTAssertTrue(schedule.importNotes?.localizedCaseInsensitiveContains("event-driven") == true)
    }

    private func makeFixture() throws -> ClaudeCoworkImportPaths {
        let documentsRoot = rootURL.appendingPathComponent("Documents/Claude", isDirectory: true)
        let supportRoot = rootURL.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        let connectorDirectory = rootURL.appendingPathComponent(".cc-connector", isDirectory: true)
        let connectorDatabaseURL = connectorDirectory.appendingPathComponent("monitor.db")

        let projectFolder = documentsRoot.appendingPathComponent("Projects/Chem 111", isDirectory: true)
        let scheduleFolder = documentsRoot.appendingPathComponent("Scheduled/cc-trend-digest", isDirectory: true)
        let extensionsFolder = supportRoot.appendingPathComponent("Claude Extensions/ant.example.demo", isDirectory: true)
        let settingsFolder = supportRoot.appendingPathComponent("Claude Extensions Settings", isDirectory: true)
        let sessionFolder = supportRoot.appendingPathComponent("claude-code-sessions/session-a", isDirectory: true)

        try createDirectory(projectFolder)
        try createDirectory(scheduleFolder)
        try createDirectory(extensionsFolder)
        try createDirectory(settingsFolder)
        try createDirectory(sessionFolder)
        try createDirectory(connectorDirectory)

        try write("# Chem 111 Notes\nImported from Claude.\n", to: projectFolder.appendingPathComponent("notes.md"))
        try write(
            """
            ---
            name: cc-trend-digest
            description: Daily 7:00 AM: Analyze CC lab trends and email a digest.
            ---

            Load the cc-labs-outreach project and email the result.
            """,
            to: scheduleFolder.appendingPathComponent("SKILL.md")
        )

        try write(
            """
            {
              "mcpServers": {
                "claude-code-connector": {
                  "command": "node",
                  "args": ["/tmp/claude-cowork-cc-plugin/dist/mcp-server.js"]
                }
              },
              "preferences": {
                "localAgentModeTrustedFolders": ["/Users/test/Documents"],
                "allowAllBrowserActions": true,
                "dispatchTrustedCodeWorkspaces": ["/Users/test/Workspace"]
              }
            }
            """,
            to: supportRoot.appendingPathComponent("claude_desktop_config.json")
        )

        try write(
            """
            {
              "extensions": {
                "ant.example.demo": {
                  "id": "ant.example.demo",
                  "version": "1.0.0",
                  "installedAt": "2026-04-01T09:00:00Z",
                  "manifest": {
                    "name": "demo-extension",
                    "display_name": "Demo Extension",
                    "version": "1.0.0",
                    "description": "Fixture extension",
                    "server": {
                      "mcp_config": {
                        "command": "node",
                        "args": ["${__dirname}/server/index.js"],
                        "env": {
                          "HOME": "${HOME}"
                        }
                      }
                    },
                    "tools": [
                      {
                        "name": "read_sheet",
                        "description": "Read a spreadsheet"
                      }
                    ]
                  }
                }
              }
            }
            """,
            to: supportRoot.appendingPathComponent("extensions-installations.json")
        )

        try write("{\"isEnabled\": true}\n", to: settingsFolder.appendingPathComponent("ant.example.demo.json"))
        try write("{\"manifest\":true}\n", to: extensionsFolder.appendingPathComponent("manifest.json"))
        try write(
            """
            {
              "createdAt": 1776495949926,
              "lastActivityAt": 1776498551747,
              "enabledMcpTools": {
                "local:Demo Extension:read_sheet": true,
                "local:claude-code-connector:schedule_list": true
              }
            }
            """,
            to: sessionFolder.appendingPathComponent("local_session.json")
        )

        try createDashboardDatabase(at: connectorDatabaseURL)

        return ClaudeCoworkImportPaths(
            claudeDocumentsRoot: documentsRoot,
            claudeSupportRoot: supportRoot,
            connectorDatabaseURL: connectorDatabaseURL
        )
    }

    private func createDashboardDatabase(at url: URL) throws {
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        guard let handle else {
            XCTFail("Expected SQLite handle")
            return
        }
        defer { sqlite3_close(handle) }

        let createSQL = """
        CREATE TABLE dashboards (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          topic TEXT,
          description TEXT,
          system_prompt TEXT,
          working_directory TEXT,
          created_at TEXT,
          message_count INTEGER
        );
        """
        XCTAssertEqual(sqlite3_exec(handle, createSQL, nil, nil, nil), SQLITE_OK)

        let insertSQL = """
        INSERT INTO dashboards (id, name, topic, description, system_prompt, working_directory, created_at, message_count)
        VALUES ('dash-1', 'LLM & ML Research Dashboard', 'research', 'Tracks hiring readiness.', 'Stay rigorous.', '/Users/test/.cowork', '2026-04-10T20:21:23.149Z', 12);
        """
        XCTAssertEqual(sqlite3_exec(handle, insertSQL, nil, nil, nil), SQLITE_OK)
    }

    private func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }

    private func write(_ contents: String, to url: URL) throws {
        try createDirectory(url.deletingLastPathComponent())
        try contents.data(using: .utf8)?.write(to: url)
    }
}
