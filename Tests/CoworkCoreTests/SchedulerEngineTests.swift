import CoworkCore
import XCTest

final class SchedulerEngineTests: XCTestCase {
    func testDailyNextFireDateUsesCalendarSemantics() {
        let task = makeScheduledTask(
            cadence: .daily(hour: 9, minute: 30, timeZoneIdentifier: "UTC"),
            nextFireAt: nil
        )
        let engine = SchedulerEngine()

        let nextFire = engine.nextFireDate(for: task, after: date("2026-04-21T08:45:00Z"))

        XCTAssertEqual(nextFire, date("2026-04-21T09:30:00Z"))
    }

    func testWeeklyNextFireDateChoosesEarliestMatchingWeekday() {
        let task = makeScheduledTask(
            cadence: .weekly(weekdays: [3, 5], hour: 14, minute: 0, timeZoneIdentifier: "UTC"),
            nextFireAt: nil
        )
        let engine = SchedulerEngine()

        let nextFire = engine.nextFireDate(for: task, after: date("2026-04-20T15:00:00Z"))

        XCTAssertEqual(nextFire, date("2026-04-21T14:00:00Z"))
    }

    func testRunImmediatelyCatchUpReturnsOccurrenceAndNextFireDate() {
        let task = makeScheduledTask(
            cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: "UTC"),
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            nextFireAt: date("2026-04-21T09:00:00Z")
        )
        let engine = SchedulerEngine()

        let evaluation = engine.evaluate(task: task, now: date("2026-04-21T09:20:00Z"))

        guard case let .runNow(occurrence) = evaluation.action else {
            return XCTFail("Expected a due occurrence.")
        }
        XCTAssertEqual(occurrence.fireDate, date("2026-04-21T09:00:00Z"))
        XCTAssertEqual(occurrence.wakeDate, date("2026-04-21T08:58:00Z"))
        XCTAssertEqual(
            occurrence.idempotencyToken,
            engine.idempotencyToken(for: task, fireDate: date("2026-04-21T09:00:00Z"))
        )
        XCTAssertEqual(evaluation.nextFireDate, date("2026-04-22T09:00:00Z"))
    }

    func testSkipMissedCatchUpDoesNotReplayLateOccurrence() {
        let task = makeScheduledTask(
            cadence: .daily(hour: 9, minute: 0, timeZoneIdentifier: "UTC"),
            catchUpPolicy: .skipMissed,
            nextFireAt: date("2026-04-21T09:00:00Z")
        )
        let engine = SchedulerEngine()

        let evaluation = engine.evaluate(task: task, now: date("2026-04-21T10:45:00Z"))

        guard case let .wait(until: nextFire) = evaluation.action else {
            return XCTFail("Expected the missed occurrence to be skipped.")
        }
        XCTAssertEqual(nextFire, date("2026-04-22T09:00:00Z"))
        XCTAssertEqual(evaluation.nextFireDate, date("2026-04-22T09:00:00Z"))
    }

    private func makeScheduledTask(
        cadence: ScheduleCadence,
        catchUpPolicy: CatchUpPolicy = .runImmediately(maximumLateness: 600),
        nextFireAt: Date?
    ) -> ScheduledTask {
        let project = Project(name: "Project", instructions: "Instructions")
        let taskSpec = TaskSpec(
            objective: "Objective",
            projectID: project.id,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .shellExec],
            disallowedActions: [],
            outputContract: "Contract",
            rollbackPreference: .gitAware
        )
        return ScheduledTask(
            name: "Scheduled Task",
            taskSpec: taskSpec,
            cadence: cadence,
            powerPolicy: .wakeOnAC,
            wakeLeadTime: 120,
            catchUpPolicy: catchUpPolicy,
            maxRuntime: 1200,
            idempotencyKey: "daily-task",
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            nextFireAt: nextFireAt
        )
    }
}
