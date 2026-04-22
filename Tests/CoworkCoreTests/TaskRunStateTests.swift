import CoworkCore
import XCTest

final class TaskRunStateTests: XCTestCase {
    func testRunTransitionsThroughApprovalAndExecutionStates() throws {
        let project = Project(name: "Project", instructions: "Instructions")
        let taskSpec = TaskSpec(
            objective: "Ship Phase 1 foundations",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileWrite, .shellExec],
            disallowedActions: [],
            outputContract: "Return working code and tests.",
            rollbackPreference: .gitAware
        )
        var run = TaskRun(taskSpecID: taskSpec.id)

        try run.transition(to: .planning, at: date("2026-04-21T12:00:00Z"), summary: "Drafting execution plan.")
        try run.transition(to: .awaitingApproval, at: date("2026-04-21T12:01:00Z"))
        try run.transition(to: .running, at: date("2026-04-21T12:02:00Z"))
        try run.transition(to: .succeeded, at: date("2026-04-21T12:03:00Z"), summary: "Foundations shipped.")

        XCTAssertEqual(run.state, .succeeded)
        XCTAssertEqual(run.summary, "Foundations shipped.")
        XCTAssertEqual(run.updatedAt, date("2026-04-21T12:03:00Z"))
    }

    func testInvalidTransitionThrows() {
        let project = Project(name: "Project", instructions: "Instructions")
        let taskSpec = TaskSpec(
            objective: "Objective",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead],
            disallowedActions: [],
            outputContract: "Contract",
            rollbackPreference: .none
        )
        var run = TaskRun(taskSpecID: taskSpec.id)

        XCTAssertThrowsError(try run.transition(to: .running)) { error in
            XCTAssertEqual(
                error as? TaskRun.TransitionError,
                .invalidTransition(from: .queued, to: .running)
            )
        }
    }
}
