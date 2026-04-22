import Foundation

public struct ScheduledOccurrence: Sendable, Equatable {
    public var fireDate: Date
    public var wakeDate: Date?
    public var idempotencyToken: String

    public init(fireDate: Date, wakeDate: Date?, idempotencyToken: String) {
        self.fireDate = fireDate
        self.wakeDate = wakeDate
        self.idempotencyToken = idempotencyToken
    }
}

public struct ScheduleEvaluation: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case wait(until: Date?)
        case runNow(ScheduledOccurrence)
        case exhausted
    }

    public var action: Action
    public var nextFireDate: Date?

    public init(action: Action, nextFireDate: Date?) {
        self.action = action
        self.nextFireDate = nextFireDate
    }
}

public struct SchedulerEngine: Sendable {
    private let calendar: Calendar

    public init(calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.calendar = calendar
    }

    public func nextFireDate(for task: ScheduledTask, after date: Date) -> Date? {
        let scheduleCalendar = configuredCalendar(for: task.cadence)
        let searchStart = date.addingTimeInterval(1)

        switch task.cadence.kind {
        case .once:
            guard let specificDate = task.cadence.specificDate, specificDate > date else {
                return nil
            }
            return specificDate
        case .daily:
            guard let hour = task.cadence.hour, let minute = task.cadence.minute else {
                return nil
            }
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.second = 0
            return scheduleCalendar.nextDate(after: searchStart, matching: components, matchingPolicy: .nextTime)
        case .weekly:
            guard let hour = task.cadence.hour, let minute = task.cadence.minute, !task.cadence.weekdays.isEmpty else {
                return nil
            }

            return task.cadence.weekdays.compactMap { weekday in
                var components = DateComponents()
                components.weekday = weekday
                components.hour = hour
                components.minute = minute
                components.second = 0
                return scheduleCalendar.nextDate(after: searchStart, matching: components, matchingPolicy: .nextTime)
            }.min()
        case .monthly:
            guard let hour = task.cadence.hour, let minute = task.cadence.minute, !task.cadence.monthDays.isEmpty else {
                return nil
            }

            return nextMonthlyFireDate(
                for: task.cadence.monthDays,
                hour: hour,
                minute: minute,
                after: searchStart,
                using: scheduleCalendar
            )
        case .custom:
            return nil
        }
    }

    public func evaluate(task: ScheduledTask, now: Date) -> ScheduleEvaluation {
        guard task.enabled else {
            return ScheduleEvaluation(action: .exhausted, nextFireDate: nil)
        }

        let candidateFireDate = task.nextFireAt ?? nextFireDate(for: task, after: now)
        guard let fireDate = candidateFireDate else {
            return ScheduleEvaluation(action: .exhausted, nextFireDate: nil)
        }

        if fireDate > now {
            return ScheduleEvaluation(action: .wait(until: fireDate), nextFireDate: fireDate)
        }

        let lateness = now.timeIntervalSince(fireDate)
        let occurrence = ScheduledOccurrence(
            fireDate: fireDate,
            wakeDate: task.wakeLeadTime > 0 ? fireDate.addingTimeInterval(-task.wakeLeadTime) : nil,
            idempotencyToken: idempotencyToken(for: task, fireDate: fireDate)
        )

        switch task.catchUpPolicy.strategy {
        case .skipMissed:
            let next = nextFireDate(for: task, after: now)
            return ScheduleEvaluation(action: .wait(until: next), nextFireDate: next)
        case .runImmediately:
            if let maximumLateness = task.catchUpPolicy.maximumLateness, lateness > maximumLateness {
                let next = nextFireDate(for: task, after: now)
                return ScheduleEvaluation(action: .wait(until: next), nextFireDate: next)
            }
            let next = nextFireDate(for: task, after: fireDate)
            return ScheduleEvaluation(action: .runNow(occurrence), nextFireDate: next)
        case .rescheduleFromNow:
            let next = nextFireDate(for: task, after: now)
            return ScheduleEvaluation(action: .wait(until: next), nextFireDate: next)
        }
    }

    public func idempotencyToken(for task: ScheduledTask, fireDate: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let encodedDate = formatter.string(from: fireDate)
        return "\(task.id.uuidString):\(task.idempotencyKey):\(encodedDate)"
    }

    private func configuredCalendar(for cadence: ScheduleCadence) -> Calendar {
        var configured = calendar
        if let identifier = cadence.timeZoneIdentifier, let timeZone = TimeZone(identifier: identifier) {
            configured.timeZone = timeZone
        }
        return configured
    }

    private func nextMonthlyFireDate(
        for monthDays: [Int],
        hour: Int,
        minute: Int,
        after date: Date,
        using calendar: Calendar
    ) -> Date? {
        let validDays = monthDays.filter { (1...31).contains($0) }.sorted()
        guard !validDays.isEmpty else {
            return nil
        }

        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        for monthOffset in 0..<24 {
            guard let monthDate = calendar.date(byAdding: .month, value: monthOffset, to: startOfMonth) else {
                continue
            }
            let yearMonth = calendar.dateComponents([.year, .month], from: monthDate)
            for day in validDays {
                var components = yearMonth
                components.day = day
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > date {
                    return candidate
                }
            }
        }
        return nil
    }
}
