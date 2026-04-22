import Foundation

public struct PermissionRequest: Sendable, Equatable {
    public var actionClass: ActionClass
    public var appBundleIdentifier: String?
    public var domain: String?
    public var path: String?
    public var isDestructive: Bool
    public var timestamp: Date

    public init(
        actionClass: ActionClass,
        appBundleIdentifier: String? = nil,
        domain: String? = nil,
        path: String? = nil,
        isDestructive: Bool = false,
        timestamp: Date = Date()
    ) {
        self.actionClass = actionClass
        self.appBundleIdentifier = appBundleIdentifier
        self.domain = domain?.lowercased()
        self.path = path
        self.isDestructive = isDestructive
        self.timestamp = timestamp
    }
}

public struct PermissionResolution: Sendable, Equatable {
    public enum Decision: String, Sendable {
        case deny
        case ask
        case allow
    }

    public var decision: Decision
    public var matchedGrant: PermissionGrant?
    public var checkpoint: CheckpointKind?
    public var reason: String

    public init(
        decision: Decision,
        matchedGrant: PermissionGrant?,
        checkpoint: CheckpointKind? = nil,
        reason: String
    ) {
        self.decision = decision
        self.matchedGrant = matchedGrant
        self.checkpoint = checkpoint
        self.reason = reason
    }
}

public struct PowerState: Sendable, Equatable {
    public var isOnACPower: Bool
    public var supportsWakeScheduling: Bool
    public var isLidClosed: Bool

    public init(isOnACPower: Bool, supportsWakeScheduling: Bool, isLidClosed: Bool) {
        self.isOnACPower = isOnACPower
        self.supportsWakeScheduling = supportsWakeScheduling
        self.isLidClosed = isLidClosed
    }
}

public struct PowerResolution: Sendable, Equatable {
    public enum Mode: String, Sendable {
        case guaranteedWake = "guaranteed_wake"
        case bestEffortCatchUp = "best_effort_catch_up"
        case blocked
    }

    public var mode: Mode
    public var note: String

    public init(mode: Mode, note: String) {
        self.mode = mode
        self.note = note
    }
}

public struct PermissionEngine: Sendable {
    public init() {}

    public func resolve(
        request: PermissionRequest,
        grants: [PermissionGrant]
    ) -> PermissionResolution {
        let applicable = grants
            .filter { isGrantActive($0, at: request.timestamp) }
            .filter { matches(actionClass: request.actionClass, grant: $0) }
            .filter { matches(scope: $0.scope, request: request) }
            .sorted { lhs, rhs in
                compare(grantA: lhs, grantB: rhs, request: request)
            }

        guard let winningGrant = applicable.first else {
            let checkpoint: CheckpointKind? = request.isDestructive ? .destructiveActionApproval : .planApproval
            return PermissionResolution(
                decision: .ask,
                matchedGrant: nil,
                checkpoint: checkpoint,
                reason: "No scoped grant matched the request."
            )
        }

        switch winningGrant.approvalMode {
        case .deny:
            return PermissionResolution(
                decision: .deny,
                matchedGrant: winningGrant,
                reason: "A deny rule matched the request scope."
            )
        case .ask:
            return PermissionResolution(
                decision: .ask,
                matchedGrant: winningGrant,
                checkpoint: request.isDestructive ? .destructiveActionApproval : .planApproval,
                reason: "A scoped grant requires human approval."
            )
        case .allowOnce, .allowAlways:
            if request.isDestructive, winningGrant.actionClass != .destructive {
                return PermissionResolution(
                    decision: .ask,
                    matchedGrant: winningGrant,
                    checkpoint: .destructiveActionApproval,
                    reason: "Destructive work requires a destructive-action grant or checkpoint."
                )
            }

            return PermissionResolution(
                decision: .allow,
                matchedGrant: winningGrant,
                reason: "A scoped allow rule matched the request."
            )
        }
    }

    public func resolvePowerPolicy(
        _ policy: PowerPolicy,
        state: PowerState
    ) -> PowerResolution {
        switch policy {
        case .bestEffort:
            return PowerResolution(
                mode: .bestEffortCatchUp,
                note: "Best-effort execution tolerates missed wakes and replays on resume."
            )
        case .wakeOnAC:
            if state.isOnACPower, state.supportsWakeScheduling {
                return PowerResolution(
                    mode: .guaranteedWake,
                    note: "Wake scheduling is available on AC power."
                )
            }
            return PowerResolution(
                mode: .bestEffortCatchUp,
                note: "AC wake requirements were not met, falling back to catch-up semantics."
            )
        case .requireWake:
            if state.supportsWakeScheduling, (!state.isLidClosed || state.isOnACPower) {
                return PowerResolution(
                    mode: .guaranteedWake,
                    note: "Wake scheduling is required and supported."
                )
            }
            return PowerResolution(
                mode: .blocked,
                note: "The device cannot guarantee wake for this task."
            )
        }
    }

    private func isGrantActive(_ grant: PermissionGrant, at timestamp: Date) -> Bool {
        if let revokedAt = grant.revokedAt, revokedAt <= timestamp {
            return false
        }
        if let expiry = grant.expiry, expiry < timestamp {
            return false
        }
        return true
    }

    private func matches(actionClass: ActionClass, grant: PermissionGrant) -> Bool {
        grant.actionClass == .any || grant.actionClass == actionClass || (actionClass == .destructive && grant.actionClass == .destructive)
    }

    private func matches(scope: PermissionScope, request: PermissionRequest) -> Bool {
        switch scope.type {
        case .global:
            return true
        case .app:
            guard let requestApp = request.appBundleIdentifier, let value = scope.value else {
                return false
            }
            return requestApp == value
        case .domain:
            guard let requestDomain = request.domain, let value = scope.value else {
                return false
            }
            return requestDomain == value || requestDomain.hasSuffix("." + value)
        case .path:
            guard let requestPath = request.path, let value = scope.value else {
                return false
            }
            return requestPath.hasPrefix(value)
        }
    }

    private func compare(grantA: PermissionGrant, grantB: PermissionGrant, request: PermissionRequest) -> Bool {
        let aScore = sortScore(for: grantA, request: request)
        let bScore = sortScore(for: grantB, request: request)
        if aScore != bScore {
            return aScore > bScore
        }
        if grantA.approvalMode == .deny, grantB.approvalMode != .deny {
            return true
        }
        if grantB.approvalMode == .deny, grantA.approvalMode != .deny {
            return false
        }
        return grantA.createdAt > grantB.createdAt
    }

    private func sortScore(for grant: PermissionGrant, request: PermissionRequest) -> Int {
        var score = 0
        if grant.approvalMode == .deny {
            score += 10_000
        }
        if grant.actionClass == request.actionClass {
            score += 1000
        } else if grant.actionClass == .any {
            score += 250
        }

        switch grant.scope.type {
        case .global:
            score += 100
        case .app:
            score += 400
        case .domain:
            score += 500
            score += grant.scope.value?.count ?? 0
        case .path:
            score += 600
            score += grant.scope.value?.count ?? 0
        }

        return score
    }
}
