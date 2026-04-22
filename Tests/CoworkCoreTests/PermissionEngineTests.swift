import CoworkCore
import XCTest

final class PermissionEngineTests: XCTestCase {
    func testSpecificPathAllowBeatsGlobalAsk() {
        let engine = PermissionEngine()
        let now = date("2026-04-21T12:00:00Z")
        let grants = [
            PermissionGrant(
                actionClass: .fileWrite,
                scope: .global,
                approvalMode: .ask,
                createdAt: now,
                updatedAt: now
            ),
            PermissionGrant(
                actionClass: .fileWrite,
                scope: .path("/Users/test/project"),
                approvalMode: .allowAlways,
                createdAt: now.addingTimeInterval(1),
                updatedAt: now.addingTimeInterval(1)
            ),
        ]

        let resolution = engine.resolve(
            request: PermissionRequest(
                actionClass: .fileWrite,
                path: "/Users/test/project/Sources/main.swift",
                timestamp: now
            ),
            grants: grants
        )

        XCTAssertEqual(resolution.decision, .allow)
        XCTAssertEqual(resolution.matchedGrant?.scope, .path("/Users/test/project"))
    }

    func testGlobalDenyOverridesMoreSpecificAllow() {
        let engine = PermissionEngine()
        let now = date("2026-04-21T12:00:00Z")
        let grants = [
            PermissionGrant(
                actionClass: .shellExec,
                scope: .global,
                approvalMode: .deny,
                createdAt: now,
                updatedAt: now
            ),
            PermissionGrant(
                actionClass: .shellExec,
                scope: .path("/Users/test/project"),
                approvalMode: .allowAlways,
                createdAt: now.addingTimeInterval(1),
                updatedAt: now.addingTimeInterval(1)
            ),
        ]

        let resolution = engine.resolve(
            request: PermissionRequest(
                actionClass: .shellExec,
                path: "/Users/test/project/scripts/build.sh",
                timestamp: now
            ),
            grants: grants
        )

        XCTAssertEqual(resolution.decision, .deny)
        XCTAssertEqual(resolution.matchedGrant?.approvalMode, .deny)
    }

    func testDestructiveWriteRequiresDestructiveCheckpointWithoutGrant() {
        let engine = PermissionEngine()
        let now = date("2026-04-21T12:00:00Z")
        let grants = [
            PermissionGrant(
                actionClass: .fileWrite,
                scope: .path("/Users/test/project"),
                approvalMode: .allowAlways,
                createdAt: now,
                updatedAt: now
            ),
        ]

        let resolution = engine.resolve(
            request: PermissionRequest(
                actionClass: .fileWrite,
                path: "/Users/test/project/Important.swift",
                isDestructive: true,
                timestamp: now
            ),
            grants: grants
        )

        XCTAssertEqual(resolution.decision, .ask)
        XCTAssertEqual(resolution.checkpoint, .destructiveActionApproval)
    }

    func testRequireWakeBlocksUnsupportedPowerState() {
        let engine = PermissionEngine()

        let resolution = engine.resolvePowerPolicy(
            .requireWake,
            state: PowerState(isOnACPower: false, supportsWakeScheduling: false, isLidClosed: true)
        )

        XCTAssertEqual(resolution.mode, .blocked)
    }
}
