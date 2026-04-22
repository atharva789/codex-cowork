import Foundation

public enum AutonomyMode: String, Codable, Sendable, CaseIterable {
    case assisted
    case autonomous
}

public enum ToolKind: String, Codable, Sendable, CaseIterable {
    case fileRead = "file_read"
    case fileWrite = "file_write"
    case fileEdit = "file_edit"
    case fileSearch = "file_search"
    case shellExec = "shell_exec"
    case git = "git"
    case browserDOM = "browser_dom"
    case browserDownload = "browser_download"
    case accessibility = "accessibility"
    case screenshot = "screenshot"
    case ocr = "ocr"
    case exportArtifact = "export_artifact"
    case reasoning = "reasoning"
}

public enum ToolExecutionLane: String, Codable, Sendable, CaseIterable {
    case deterministicLocal = "deterministic_local"
    case browser
    case computerUse = "computer_use"
    case reasoning
}

public enum ModelRole: String, Codable, Sendable, CaseIterable {
    case planner
    case coder
    case fallback
}

public struct ModelRoute: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var role: ModelRole
    public var modelName: String
    public var purpose: String

    public init(
        id: UUID = UUID(),
        role: ModelRole,
        modelName: String,
        purpose: String
    ) {
        self.id = id
        self.role = role
        self.modelName = modelName
        self.purpose = purpose
    }
}

public struct OrchestrationPolicy: Codable, Sendable, Equatable {
    public var modelRoutes: [ModelRoute]
    public var toolOrder: [ToolExecutionLane]

    public init(modelRoutes: [ModelRoute], toolOrder: [ToolExecutionLane]) {
        self.modelRoutes = modelRoutes
        self.toolOrder = toolOrder
    }

    public static let openAIDefault = OrchestrationPolicy(
        modelRoutes: [
            ModelRoute(
                role: .planner,
                modelName: "gpt-5.1",
                purpose: "Planning, ambiguity handling, and cross-tool orchestration."
            ),
            ModelRoute(
                role: .coder,
                modelName: "gpt-5.1-codex",
                purpose: "Code editing, shell/file loops, and implementation work."
            ),
            ModelRoute(
                role: .fallback,
                modelName: "computer-use-preview",
                purpose: "Experimental fallback for direct computer control only when local bridges fail."
            ),
        ],
        toolOrder: [.deterministicLocal, .browser, .computerUse, .reasoning]
    )
}

public enum RollbackPreference: String, Codable, Sendable, CaseIterable {
    case none
    case snapshot
    case gitAware
}

public enum ActionClass: String, Codable, Sendable, CaseIterable {
    case any
    case fileRead = "file_read"
    case fileWrite = "file_write"
    case shellExec = "shell_exec"
    case git = "git"
    case browser = "browser"
    case computerUse = "computer_use"
    case power = "power"
    case destructive = "destructive"
    case network = "network"
}

public enum ApprovalMode: String, Codable, Sendable, CaseIterable {
    case deny
    case ask
    case allowOnce = "allow_once"
    case allowAlways = "allow_always"
}

public enum PermissionScopeType: String, Codable, Sendable, CaseIterable {
    case global
    case app
    case domain
    case path
}

public struct PermissionScope: Codable, Sendable, Equatable {
    public var type: PermissionScopeType
    public var value: String?

    public init(type: PermissionScopeType, value: String? = nil) {
        self.type = type
        self.value = value
    }

    public static let global = PermissionScope(type: .global)
    public static func app(_ bundleIdentifier: String) -> PermissionScope {
        PermissionScope(type: .app, value: bundleIdentifier)
    }

    public static func domain(_ host: String) -> PermissionScope {
        PermissionScope(type: .domain, value: host.lowercased())
    }

    public static func path(_ path: String) -> PermissionScope {
        PermissionScope(type: .path, value: path)
    }
}

public enum RunState: String, Codable, Sendable, CaseIterable {
    case queued
    case planning
    case awaitingApproval = "awaiting_approval"
    case running
    case blocked
    case succeeded
    case failed
    case canceled
}

public enum CheckpointKind: String, Codable, Sendable, CaseIterable {
    case planApproval = "plan_approval"
    case destructiveActionApproval = "destructive_action_approval"
    case authBoundary = "auth_boundary"
    case ambiguousIntent = "ambiguous_intent"
    case recoveryDecision = "recovery_decision"
}

public enum CheckpointStatus: String, Codable, Sendable, CaseIterable {
    case pending
    case approved
    case rejected
}

public enum BrowserKind: String, Codable, Sendable, CaseIterable {
    case chrome
    case chromium
    case edge
}

public enum BrowserProfileMode: String, Codable, Sendable, CaseIterable {
    case isolated
    case attached
}

public enum BrowserVisibilityMode: String, Codable, Sendable, CaseIterable {
    case visible
    case headless
}

public enum ComputerActionKind: String, Codable, Sendable, CaseIterable {
    case click
    case doubleClick = "double_click"
    case typeText = "type_text"
    case keyChord = "key_chord"
    case drag
    case scroll
    case focusWindow = "focus_window"
}

public enum PowerPolicy: String, Codable, Sendable, CaseIterable {
    case bestEffort = "best_effort"
    case wakeOnAC = "wake_on_ac"
    case requireWake = "require_wake"
}

public struct CatchUpPolicy: Codable, Sendable, Equatable {
    public enum Strategy: String, Codable, Sendable, CaseIterable {
        case skipMissed = "skip_missed"
        case runImmediately = "run_immediately"
        case rescheduleFromNow = "reschedule_from_now"
    }

    public var strategy: Strategy
    public var maximumLateness: TimeInterval?

    public init(strategy: Strategy, maximumLateness: TimeInterval? = nil) {
        self.strategy = strategy
        self.maximumLateness = maximumLateness
    }

    public static let skipMissed = CatchUpPolicy(strategy: .skipMissed)
    public static func runImmediately(maximumLateness: TimeInterval? = nil) -> CatchUpPolicy {
        CatchUpPolicy(strategy: .runImmediately, maximumLateness: maximumLateness)
    }

    public static let rescheduleFromNow = CatchUpPolicy(strategy: .rescheduleFromNow)
}

public enum ReplayPolicy: String, Codable, Sendable, CaseIterable {
    case never
    case retryLatest = "retry_latest"
    case replayWindow = "replay_window"
}

public enum EventKind: String, Codable, Sendable, CaseIterable {
    case projectUpdated = "project_updated"
    case permissionEvaluated = "permission_evaluated"
    case scheduledRunQueued = "scheduled_run_queued"
    case runStateChanged = "run_state_changed"
    case toolInvocationRequested = "tool_invocation_requested"
    case diagnostic
}

public enum EventLevel: String, Codable, Sendable, CaseIterable {
    case info
    case warning
    case error
}

public struct WorkspaceBookmark: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var displayPath: String
    public var bookmarkData: Data?
    public var isSecurityScoped: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        displayPath: String,
        bookmarkData: Data? = nil,
        isSecurityScoped: Bool,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.displayPath = displayPath
        self.bookmarkData = bookmarkData
        self.isSecurityScoped = isSecurityScoped
        self.createdAt = createdAt
    }
}

public struct BrowserGrant: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var domain: String
    public var grantedAt: Date

    public init(id: UUID = UUID(), domain: String, grantedAt: Date = Date()) {
        self.id = id
        self.domain = domain.lowercased()
        self.grantedAt = grantedAt
    }
}

public struct ImportedDataOrigin: Codable, Sendable, Equatable {
    public var system: String
    public var identifier: String
    public var reference: String?

    public init(system: String, identifier: String, reference: String? = nil) {
        self.system = system
        self.identifier = identifier
        self.reference = reference
    }
}

public struct AppConfiguration: Codable, Sendable, Equatable {
    public var generalSystemInstructions: String
    public var preferredRuntime: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        generalSystemInstructions: String = AppConfiguration.defaultGeneralSystemInstructions,
        preferredRuntime: String = "codex_cli",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.generalSystemInstructions = generalSystemInstructions
        self.preferredRuntime = preferredRuntime
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public static let defaultGeneralSystemInstructions = """
    Act as a local-first automation agent. Prefer concrete tool use over placeholders, verify external side effects before claiming completion, and clearly state when a workflow still needs live authentication, browser control, or human review.
    """
}

public struct Project: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var instructions: String
    public var bookmarks: [WorkspaceBookmark]
    public var memorySummary: String
    public var browserGrants: [BrowserGrant]
    public var scheduleIDs: [UUID]
    public var origin: ImportedDataOrigin?
    public var importNotes: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        instructions: String,
        bookmarks: [WorkspaceBookmark] = [],
        memorySummary: String = "",
        browserGrants: [BrowserGrant] = [],
        scheduleIDs: [UUID] = [],
        origin: ImportedDataOrigin? = nil,
        importNotes: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.instructions = instructions
        self.bookmarks = bookmarks
        self.memorySummary = memorySummary
        self.browserGrants = browserGrants
        self.scheduleIDs = scheduleIDs
        self.origin = origin
        self.importNotes = importNotes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct TaskSpec: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var objective: String
    public var projectID: UUID
    public var autonomyMode: AutonomyMode
    public var allowedTools: [ToolKind]
    public var disallowedActions: [ActionClass]
    public var systemInstructions: String?
    public var outputContract: String
    public var preferredModelName: String?
    public var requestedMode: String?
    public var rollbackPreference: RollbackPreference
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        objective: String,
        projectID: UUID,
        autonomyMode: AutonomyMode,
        allowedTools: [ToolKind],
        disallowedActions: [ActionClass],
        systemInstructions: String? = nil,
        outputContract: String,
        preferredModelName: String? = nil,
        requestedMode: String? = nil,
        rollbackPreference: RollbackPreference,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.objective = objective
        self.projectID = projectID
        self.autonomyMode = autonomyMode
        self.allowedTools = allowedTools
        self.disallowedActions = disallowedActions
        self.systemInstructions = systemInstructions
        self.outputContract = outputContract
        self.preferredModelName = preferredModelName
        self.requestedMode = requestedMode
        self.rollbackPreference = rollbackPreference
        self.createdAt = createdAt
    }
}

public struct ExecutionCheckpoint: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: CheckpointKind
    public var status: CheckpointStatus
    public var note: String
    public var createdAt: Date
    public var resolvedAt: Date?

    public init(
        id: UUID = UUID(),
        kind: CheckpointKind,
        status: CheckpointStatus,
        note: String,
        createdAt: Date = Date(),
        resolvedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.note = note
        self.createdAt = createdAt
        self.resolvedAt = resolvedAt
    }
}

public struct TaskRun: Codable, Sendable, Identifiable, Equatable {
    public enum TransitionError: Error, Equatable {
        case invalidTransition(from: RunState, to: RunState)
    }

    public var id: UUID
    public var taskSpecID: UUID
    public var scheduledTaskID: UUID?
    public var threadID: UUID?
    public var state: RunState
    public var idempotencyToken: String?
    public var checkpoints: [ExecutionCheckpoint]
    public var summary: String
    public var failureSummary: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        taskSpecID: UUID,
        scheduledTaskID: UUID? = nil,
        threadID: UUID? = nil,
        state: RunState = .queued,
        idempotencyToken: String? = nil,
        checkpoints: [ExecutionCheckpoint] = [],
        summary: String = "",
        failureSummary: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.taskSpecID = taskSpecID
        self.scheduledTaskID = scheduledTaskID
        self.threadID = threadID
        self.state = state
        self.idempotencyToken = idempotencyToken
        self.checkpoints = checkpoints
        self.summary = summary
        self.failureSummary = failureSummary
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public mutating func transition(
        to newState: RunState,
        at timestamp: Date = Date(),
        summary: String? = nil,
        failureSummary: String? = nil
    ) throws {
        guard Self.allowedTransitions[state, default: []].contains(newState) else {
            throw TransitionError.invalidTransition(from: state, to: newState)
        }

        state = newState
        if let summary {
            self.summary = summary
        }
        if let failureSummary {
            self.failureSummary = failureSummary
        }
        updatedAt = timestamp
    }

    public static let allowedTransitions: [RunState: Set<RunState>] = [
        .queued: [.planning, .canceled],
        .planning: [.awaitingApproval, .running, .failed, .canceled],
        .awaitingApproval: [.running, .failed, .canceled],
        .running: [.blocked, .succeeded, .failed, .canceled],
        .blocked: [.running, .failed, .canceled],
        .succeeded: [],
        .failed: [],
        .canceled: [],
    ]
}

public struct ScheduleCadence: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case once
        case daily
        case weekly
        case monthly
        case custom
    }

    public var kind: Kind
    public var hour: Int?
    public var minute: Int?
    public var weekdays: [Int]
    public var monthDays: [Int]
    public var specificDate: Date?
    public var timeZoneIdentifier: String?
    public var customExpression: String?

    public init(
        kind: Kind,
        hour: Int? = nil,
        minute: Int? = nil,
        weekdays: [Int] = [],
        monthDays: [Int] = [],
        specificDate: Date? = nil,
        timeZoneIdentifier: String? = nil,
        customExpression: String? = nil
    ) {
        self.kind = kind
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.monthDays = monthDays
        self.specificDate = specificDate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.customExpression = customExpression
    }

    public static func once(_ date: Date) -> ScheduleCadence {
        ScheduleCadence(kind: .once, specificDate: date)
    }

    public static func daily(hour: Int, minute: Int, timeZoneIdentifier: String? = nil) -> ScheduleCadence {
        ScheduleCadence(kind: .daily, hour: hour, minute: minute, timeZoneIdentifier: timeZoneIdentifier)
    }

    public static func weekly(
        weekdays: [Int],
        hour: Int,
        minute: Int,
        timeZoneIdentifier: String? = nil
    ) -> ScheduleCadence {
        ScheduleCadence(
            kind: .weekly,
            hour: hour,
            minute: minute,
            weekdays: weekdays.sorted(),
            timeZoneIdentifier: timeZoneIdentifier
        )
    }

    public static func monthly(
        monthDays: [Int],
        hour: Int,
        minute: Int,
        timeZoneIdentifier: String? = nil
    ) -> ScheduleCadence {
        ScheduleCadence(
            kind: .monthly,
            hour: hour,
            minute: minute,
            monthDays: monthDays.sorted(),
            timeZoneIdentifier: timeZoneIdentifier
        )
    }

    public static func custom(_ expression: String) -> ScheduleCadence {
        ScheduleCadence(kind: .custom, customExpression: expression)
    }
}

public struct ScheduledTask: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var taskSpec: TaskSpec
    public var cadence: ScheduleCadence
    public var powerPolicy: PowerPolicy
    public var wakeLeadTime: TimeInterval
    public var catchUpPolicy: CatchUpPolicy
    public var maxRuntime: TimeInterval
    public var idempotencyKey: String
    public var replayPolicy: ReplayPolicy
    public var maxConcurrency: Int
    public var retryBudget: Int
    public var enabled: Bool
    public var nextFireAt: Date?
    public var lastPlannedFireAt: Date?
    public var sourceDescription: String?
    public var origin: ImportedDataOrigin?
    public var importNotes: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        taskSpec: TaskSpec,
        cadence: ScheduleCadence,
        powerPolicy: PowerPolicy,
        wakeLeadTime: TimeInterval,
        catchUpPolicy: CatchUpPolicy,
        maxRuntime: TimeInterval,
        idempotencyKey: String,
        replayPolicy: ReplayPolicy,
        maxConcurrency: Int,
        retryBudget: Int,
        enabled: Bool = true,
        nextFireAt: Date? = nil,
        lastPlannedFireAt: Date? = nil,
        sourceDescription: String? = nil,
        origin: ImportedDataOrigin? = nil,
        importNotes: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.taskSpec = taskSpec
        self.cadence = cadence
        self.powerPolicy = powerPolicy
        self.wakeLeadTime = wakeLeadTime
        self.catchUpPolicy = catchUpPolicy
        self.maxRuntime = maxRuntime
        self.idempotencyKey = idempotencyKey
        self.replayPolicy = replayPolicy
        self.maxConcurrency = maxConcurrency
        self.retryBudget = retryBudget
        self.enabled = enabled
        self.nextFireAt = nextFireAt
        self.lastPlannedFireAt = lastPlannedFireAt
        self.sourceDescription = sourceDescription
        self.origin = origin
        self.importNotes = importNotes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PermissionGrant: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var actionClass: ActionClass
    public var scope: PermissionScope
    public var approvalMode: ApprovalMode
    public var expiry: Date?
    public var revokedAt: Date?
    public var revocationSource: String?
    public var origin: ImportedDataOrigin?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        actionClass: ActionClass,
        scope: PermissionScope,
        approvalMode: ApprovalMode,
        expiry: Date? = nil,
        revokedAt: Date? = nil,
        revocationSource: String? = nil,
        origin: ImportedDataOrigin? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.actionClass = actionClass
        self.scope = scope
        self.approvalMode = approvalMode
        self.expiry = expiry
        self.revokedAt = revokedAt
        self.revocationSource = revocationSource
        self.origin = origin
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum CompatibleExtensionSourceKind: String, Codable, Sendable, CaseIterable {
    case claudeDesktopExtension = "claude_desktop_extension"
    case claudeDesktopConfigServer = "claude_desktop_config_server"
    case codexMarketplace = "codex_marketplace"
    case codexMCPRegistry = "codex_mcp_registry"
    case userDefinedMCP = "user_defined_mcp"
    case bundledCodexPlugin = "bundled_codex_plugin"
}

public struct CompatibleExtensionTool: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var description: String
    public var wasUsed: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        description: String,
        wasUsed: Bool = false
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.wasUsed = wasUsed
    }
}

public struct CompatibleExtension: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var displayName: String
    public var version: String?
    public var sourceKind: CompatibleExtensionSourceKind
    public var origin: ImportedDataOrigin
    public var launchCommand: String?
    public var launchArguments: [String]
    public var launchEnvironment: [String: String]
    public var installPath: String?
    public var manifestPath: String?
    public var toolDescriptors: [CompatibleExtensionTool]
    public var enabled: Bool
    public var inUse: Bool
    public var usageCount: Int
    public var compatibilityNotes: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        displayName: String,
        version: String? = nil,
        sourceKind: CompatibleExtensionSourceKind,
        origin: ImportedDataOrigin,
        launchCommand: String? = nil,
        launchArguments: [String] = [],
        launchEnvironment: [String: String] = [:],
        installPath: String? = nil,
        manifestPath: String? = nil,
        toolDescriptors: [CompatibleExtensionTool] = [],
        enabled: Bool,
        inUse: Bool,
        usageCount: Int = 0,
        compatibilityNotes: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.version = version
        self.sourceKind = sourceKind
        self.origin = origin
        self.launchCommand = launchCommand
        self.launchArguments = launchArguments
        self.launchEnvironment = launchEnvironment
        self.installPath = installPath
        self.manifestPath = manifestPath
        self.toolDescriptors = toolDescriptors
        self.enabled = enabled
        self.inUse = inUse
        self.usageCount = usageCount
        self.compatibilityNotes = compatibilityNotes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct BrowserSession: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var browserKind: BrowserKind
    public var profileMode: BrowserProfileMode
    public var visibilityMode: BrowserVisibilityMode
    public var domainGrants: [String]
    public var downloadDirectory: String?
    public var authIsolationToken: String?

    public init(
        id: UUID = UUID(),
        browserKind: BrowserKind,
        profileMode: BrowserProfileMode,
        visibilityMode: BrowserVisibilityMode,
        domainGrants: [String],
        downloadDirectory: String? = nil,
        authIsolationToken: String? = nil
    ) {
        self.id = id
        self.browserKind = browserKind
        self.profileMode = profileMode
        self.visibilityMode = visibilityMode
        self.domainGrants = domainGrants.map { $0.lowercased() }
        self.downloadDirectory = downloadDirectory
        self.authIsolationToken = authIsolationToken
    }
}

public struct ComputerTarget: Codable, Sendable, Equatable {
    public var semanticIdentifier: String
    public var fallbackX: Double?
    public var fallbackY: Double?
    public var confidence: Double
    public var verificationPredicate: String

    public init(
        semanticIdentifier: String,
        fallbackX: Double? = nil,
        fallbackY: Double? = nil,
        confidence: Double,
        verificationPredicate: String
    ) {
        self.semanticIdentifier = semanticIdentifier
        self.fallbackX = fallbackX
        self.fallbackY = fallbackY
        self.confidence = confidence
        self.verificationPredicate = verificationPredicate
    }
}

public struct ComputerAction: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: ComputerActionKind
    public var target: ComputerTarget
    public var retryBudget: Int

    public init(
        id: UUID = UUID(),
        kind: ComputerActionKind,
        target: ComputerTarget,
        retryBudget: Int
    ) {
        self.id = id
        self.kind = kind
        self.target = target
        self.retryBudget = retryBudget
    }
}

public struct AgentEvent: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: EventKind
    public var level: EventLevel
    public var message: String
    public var projectID: UUID?
    public var runID: UUID?
    public var metadata: [String: String]
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        kind: EventKind,
        level: EventLevel = .info,
        message: String,
        projectID: UUID? = nil,
        runID: UUID? = nil,
        metadata: [String: String] = [:],
        timestamp: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.level = level
        self.message = message
        self.projectID = projectID
        self.runID = runID
        self.metadata = metadata
        self.timestamp = timestamp
    }
}
