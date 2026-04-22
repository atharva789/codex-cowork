import AppKit
import CoworkCore
import Foundation

enum ComposerMode: String, CaseIterable, Identifiable {
    case ask = "Ask"
    case agent = "Agent"
    case edit = "Edit"

    var id: String { rawValue }
}

enum SidebarSectionKey: String, CaseIterable, Hashable {
    case scheduled
    case dispatch
    case pinned
    case recents
}

enum InspectorPanelKey: String, CaseIterable, Hashable {
    case instructions
    case scheduled
    case context
    case mcp
}

enum ScheduleDraftCadenceKind: String, CaseIterable, Identifiable {
    case daily = "Daily"
    case weekly = "Weekly"
    case monthly = "Monthly"

    var id: String { rawValue }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var appConfiguration = AppConfiguration()
    @Published private(set) var projects: [Project] = []
    @Published private(set) var taskSpecs: [TaskSpec] = []
    @Published private(set) var schedules: [ScheduledTask] = []
    @Published private(set) var runs: [TaskRun] = []
    @Published private(set) var events: [AgentEvent] = []
    @Published private(set) var permissionGrants: [PermissionGrant] = []
    @Published private(set) var compatibleExtensions: [CompatibleExtension] = []
    @Published private(set) var codexAccount = CodexAccountSnapshot.unavailable
    @Published private(set) var codexMCPServers: [CodexMCPServerRecord] = []
    @Published private(set) var codexMarketplaces: [CodexMarketplaceRecord] = []
    @Published private(set) var codexPlugins: [CodexPluginRecord] = []
    @Published private(set) var codexWarnings: [String] = []
    @Published private(set) var mcpValidationResults: [MCPServerValidationResult] = []
    @Published private(set) var mcpValidationInProgress = false
    @Published private(set) var lastMCPValidationAt: Date?
    @Published private(set) var lastImportSummary: ClaudeCoworkImportSummary?
    @Published private(set) var isImporting = false
    @Published private(set) var statusMessage = "Bootstrapping local store..."
    @Published private(set) var lastRefreshAt: Date?
    @Published private(set) var conversations: [ConversationThread] = []
    @Published private(set) var backgroundProcesses: [BackgroundProcessRecord] = []
    @Published private(set) var artifacts: [ArtifactRecord] = []
    @Published private(set) var composerFocusNonce = UUID()
    @Published private(set) var workspaceSelectionByProjectID: [UUID: UUID] = [:]

    @Published var activePage: WorkspacePage = .projects
    @Published var activeProjectID: UUID?
    @Published var activeConversationID: UUID?
    @Published var sidebarCollapsed = false
    @Published var keepAwakeEnabled = true
    @Published var composerText = ""
    @Published var composerTaskSystemInstructions = ""
    @Published var composerUtilityExpanded = false
    @Published var interfaceScale = 0.92
    @Published var composerMode: ComposerMode = .ask
    @Published var selectedModelName = "Codex default"
    @Published var quickTaskPresented = false
    @Published var quickTaskText = ""
    @Published var quickTaskSystemInstructions = ""
    @Published var quickTaskProjectID: UUID?
    @Published var searchPresented = false
    @Published var searchQuery = ""
    @Published var newTaskText = ""
    @Published var newTaskSystemInstructions = ""
    @Published var newTaskProjectID: UUID?
    @Published var dispatchSelectedConversationID: UUID?
    @Published var scheduleComposerPresented = false
    @Published var scheduleDraftProjectID: UUID?
    @Published var scheduleDraftName = ""
    @Published var scheduleDraftObjective = ""
    @Published var scheduleDraftSystemInstructions = ""
    @Published var scheduleDraftCadenceKind: ScheduleDraftCadenceKind = .daily
    @Published var scheduleDraftHour = 9
    @Published var scheduleDraftMinute = 0
    @Published var scheduleDraftWeekdays = Set([2])
    @Published var scheduleDraftMonthDay = 1
    @Published var accountSheetPresented = false
    @Published private(set) var codexLoginInProgress = false
    @Published private var expandedSidebarSections = Set(SidebarSectionKey.allCases)
    @Published private var expandedInspectorPanels = Set(InspectorPanelKey.allCases)

    var accountDisplayName: String {
        if codexAccount.isLoggedIn {
            return "ChatGPT account"
        }
        if codexAccount.isInstalled {
            return "Connect ChatGPT"
        }
        return "Install Codex"
    }

    var accountSubtitle: String {
        codexAccount.statusLine
    }

    var availableModels: [String] {
        var models = ["Codex default", "GPT-5.4", "GPT-5.4-mini"]
        if let defaultModelName = codexAccount.defaultModelName,
           models.contains(defaultModelName) == false {
            models.insert(defaultModelName, at: 1)
        }
        return models
    }

    private let schedulerEngine = SchedulerEngine()
    private let schedulerPollIntervalNanoseconds: UInt64 = 20_000_000_000
    private let executorPollIntervalNanoseconds: UInt64 = 4_000_000_000

    private var hasBootstrapped = false
    private var schedulerLoopTask: Task<Void, Never>?
    private var executorLoopTask: Task<Void, Never>?
    private var codexLoginPollingTask: Task<Void, Never>?
    private var claudeRecoveredArchive = ClaudeRecoveredConversationArchive.empty
    private(set) var store: LocalStore?

    deinit {
        schedulerLoopTask?.cancel()
        executorLoopTask?.cancel()
        codexLoginPollingTask?.cancel()
    }

    var selectedProject: Project? {
        guard let activeProjectID else {
            return pinnedProjects.first ?? projects.first
        }
        return projects.first { $0.id == activeProjectID }
    }

    var selectedConversation: ConversationThread? {
        guard let activeConversationID else {
            return nil
        }
        return conversations.first { $0.id == activeConversationID }
    }

    var selectedScheduledTask: ScheduledTask? {
        guard case let .scheduledTask(scheduleID) = activePage else {
            return nil
        }
        return schedules.first { $0.id == scheduleID }
    }

    var pinnedProjects: [Project] {
        projects.sorted { lhs, rhs in
            let lhsScheduleCount = projectSchedules(lhs.id).count
            let rhsScheduleCount = projectSchedules(rhs.id).count
            if lhsScheduleCount != rhsScheduleCount {
                return lhsScheduleCount > rhsScheduleCount
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    var recentThreads: [ConversationThread] {
        conversations.sorted { lhs, rhs in
            if lhs.lastActivityAt == rhs.lastActivityAt {
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            return lhs.lastActivityAt > rhs.lastActivityAt
        }
    }

    func bootstrapIfNeeded() async {
        guard !hasBootstrapped else {
            return
        }
        hasBootstrapped = true

        do {
            let store = try LocalStore(rootURL: try applicationSupportRoot())
            self.store = store

            let hadExistingProjects = try await !store.projects().isEmpty
            let summary = try await importClaude(into: store)
            if !summary.hasImportableData && !hadExistingProjects {
                try await store.seedDemoDataIfNeeded()
            }

            try await refresh(reloadClaudeArchive: true)
            startSchedulerLoopIfNeeded()
            startExecutorLoopIfNeeded()

            if let summary = lastImportSummary, summary.hasImportableData {
                statusMessage = summaryMessage(for: summary)
            } else {
                statusMessage = "Local store ready."
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func reimportClaude() async {
        guard let store else {
            return
        }

        do {
            _ = try await importClaude(into: store)
            try await refresh(reloadClaudeArchive: true)
            if let summary = lastImportSummary {
                statusMessage = summaryMessage(for: summary)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func refresh(reloadClaudeArchive: Bool = false) async throws {
        guard let store else {
            return
        }

        async let appConfiguration = store.appConfiguration()
        async let projects = store.projects()
        async let taskSpecs = store.taskSpecs()
        async let schedules = store.scheduledTasks()
        async let runs = store.runs()
        async let events = store.recentEvents(limit: 100)
        async let grants = store.permissionGrants()
        async let compatibleExtensions = store.compatibleExtensions()

        self.appConfiguration = try await appConfiguration
        self.projects = try await projects
        self.taskSpecs = try await taskSpecs
        self.schedules = try await schedules
        self.runs = try await runs
        self.events = try await events
        self.permissionGrants = try await grants
        self.compatibleExtensions = try await compatibleExtensions
        let codexSnapshot = await CodexCLI.shared.snapshot()
        codexAccount = codexSnapshot.account
        codexMCPServers = codexSnapshot.mcpServers
        codexMarketplaces = codexSnapshot.marketplaces
        codexPlugins = codexSnapshot.plugins
        codexWarnings = codexSnapshot.warnings
        if reloadClaudeArchive {
            claudeRecoveredArchive = await loadClaudeRecoveredArchive()
        }
        hydrateArtifacts()
        hydratePresentationState()
        syncBackgroundProcessesFromRuns()
        lastRefreshAt = Date()
    }

    func toggleSidebar() {
        sidebarCollapsed.toggle()
    }

    func isSidebarSectionExpanded(_ section: SidebarSectionKey) -> Bool {
        expandedSidebarSections.contains(section)
    }

    func toggleSidebarSection(_ section: SidebarSectionKey) {
        if expandedSidebarSections.contains(section) {
            expandedSidebarSections.remove(section)
        } else {
            expandedSidebarSections.insert(section)
        }
    }

    func isInspectorPanelExpanded(_ panel: InspectorPanelKey) -> Bool {
        expandedInspectorPanels.contains(panel)
    }

    func toggleInspectorPanel(_ panel: InspectorPanelKey) {
        if expandedInspectorPanels.contains(panel) {
            expandedInspectorPanels.remove(panel)
        } else {
            expandedInspectorPanels.insert(panel)
        }
    }

    func showProjectsPage() {
        activeConversationID = nil
        activePage = .projects
    }

    func showNewTaskPage(prefillProjectID: UUID? = nil) {
        newTaskProjectID = prefillProjectID ?? selectedProject?.id ?? pinnedProjects.first?.id ?? projects.first?.id
        if newTaskText.isEmpty {
            newTaskText = ""
        }
        if activePage != .newTask {
            newTaskSystemInstructions = ""
        }
        activeConversationID = nil
        activePage = .newTask
    }

    func showScheduledPage() {
        activeConversationID = nil
        activePage = .scheduled
    }

    func showScheduledTask(_ scheduleID: UUID) {
        activeConversationID = nil
        if let schedule = schedules.first(where: { $0.id == scheduleID }) {
            activeProjectID = schedule.taskSpec.projectID
            activePage = .scheduledTask(scheduleID)
        } else {
            activePage = .scheduled
        }
    }

    func showDispatchPage() {
        activeConversationID = nil
        if dispatchSelectedConversationID == nil {
            dispatchSelectedConversationID = dispatchConversations().first?.id
        }
        activePage = .dispatch
    }

    func showCustomizePage() {
        activeConversationID = nil
        activePage = .customize
    }

    func selectProject(_ projectID: UUID) {
        activeProjectID = projectID
        activeConversationID = nil
        activePage = .project(projectID)
    }

    func focusConversationInline(_ conversationID: UUID) {
        guard let conversation = conversations.first(where: { $0.id == conversationID }) else {
            return
        }
        activeProjectID = conversation.projectID
        activeConversationID = conversationID
        activePage = .project(conversation.projectID)
    }

    func openConversation(_ conversationID: UUID) {
        guard let conversation = conversations.first(where: { $0.id == conversationID }) else {
            return
        }
        activeProjectID = conversation.projectID
        activeConversationID = conversationID
        activePage = .conversation(conversationID)
    }

    func selectDispatchConversation(_ conversationID: UUID) {
        dispatchSelectedConversationID = conversationID
        activeConversationID = conversationID
        activeProjectID = conversations.first(where: { $0.id == conversationID })?.projectID
        activePage = .dispatch
    }

    func closeConversation() {
        if let conversationID = activeConversationID,
           let conversation = conversations.first(where: { $0.id == conversationID }),
           let scheduleID = conversation.sourceScheduleID {
            activeConversationID = nil
            activeProjectID = conversation.projectID
            activePage = .scheduledTask(scheduleID)
            return
        }
        if let activeProjectID {
            activeConversationID = nil
            activePage = .project(activeProjectID)
            return
        }
        activeConversationID = nil
        activePage = .projects
    }

    func beginNewTask() {
        let targetProjectID: UUID?
        switch activePage {
        case let .project(projectID):
            targetProjectID = projectID
        case let .scheduledTask(scheduleID):
            targetProjectID = schedules.first(where: { $0.id == scheduleID })?.taskSpec.projectID
        default:
            targetProjectID = selectedProject?.id ?? pinnedProjects.first?.id ?? projects.first?.id
        }

        guard let targetProjectID else {
            statusMessage = "Import or create a project before starting a task."
            return
        }

        quickTaskProjectID = targetProjectID
        quickTaskText = ""
        quickTaskSystemInstructions = ""
        quickTaskPresented = true
    }

    func toggleComposerUtilityPanel() {
        composerUtilityExpanded.toggle()
        composerFocusNonce = UUID()
    }

    func zoomIn() {
        interfaceScale = min(interfaceScale + 0.08, 1.32)
    }

    func zoomOut() {
        interfaceScale = max(interfaceScale - 0.08, 0.72)
    }

    func resetZoom() {
        interfaceScale = 0.92
    }

    func launchComposerTask() async {
        guard let project = selectedProject else {
            statusMessage = "Pick a project before launching a task."
            return
        }

        let prompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            composerFocusNonce = UUID()
            return
        }

        do {
            let existingThreadID = (selectedConversation?.projectID == project.id && selectedConversation?.sourceRunID != nil)
                ? selectedConversation?.id
                : nil
            let run = try await enqueueManualTask(
                prompt: prompt,
                projectID: project.id,
                threadID: existingThreadID,
                systemInstructions: composerTaskSystemInstructions,
                preferredModelName: selectedModelName,
                requestedMode: composerMode.rawValue
            )
            let conversationID = threadID(for: run)
            composerText = ""
            composerTaskSystemInstructions = ""
            composerUtilityExpanded = false
            try await refresh()
            focusConversationInline(conversationID)
            dispatchSelectedConversationID = conversationID
            statusMessage = existingThreadID == nil ? "Task queued in Dispatch on this Mac." : "Reply queued in this thread."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func launchQuickTask() async {
        guard let projectID = quickTaskProjectID ?? selectedProject?.id else {
            statusMessage = "Pick a project before launching a task."
            return
        }

        let prompt = quickTaskText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            return
        }

        do {
            let run = try await enqueueManualTask(
                prompt: prompt,
                projectID: projectID,
                systemInstructions: quickTaskSystemInstructions,
                preferredModelName: selectedModelName,
                requestedMode: composerMode.rawValue
            )
            quickTaskText = ""
            quickTaskSystemInstructions = ""
            quickTaskPresented = false
            try await refresh()
            dispatchSelectedConversationID = threadID(for: run)
            statusMessage = "Task queued in Dispatch on this Mac."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func launchNewTaskPageTask() async {
        guard let projectID = newTaskProjectID ?? selectedProject?.id else {
            statusMessage = "Pick a project before launching a task."
            return
        }

        let prompt = newTaskText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            return
        }

        do {
            let run = try await enqueueManualTask(
                prompt: prompt,
                projectID: projectID,
                systemInstructions: newTaskSystemInstructions,
                preferredModelName: selectedModelName,
                requestedMode: composerMode.rawValue
            )
            newTaskText = ""
            newTaskSystemInstructions = ""
            try await refresh()
            let conversationID = threadID(for: run)
            dispatchSelectedConversationID = conversationID
            focusConversationInline(conversationID)
            statusMessage = "Task queued in Dispatch on this Mac."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func runScheduledTaskNow(_ scheduleID: UUID) async {
        guard let task = schedules.first(where: { $0.id == scheduleID }) else {
            statusMessage = "The scheduled task could not be found."
            return
        }

        do {
            let run = try await enqueueScheduledRun(
                for: task,
                fireDate: Date(),
                idempotencyToken: schedulerEngine.idempotencyToken(for: task, fireDate: Date()),
                trigger: "manual_run_now",
                nextFireDate: task.nextFireAt
            )
            try await refresh()
            showScheduledTask(scheduleID)
            if let run {
                activeConversationID = threadID(for: run)
            }
            statusMessage = "Scheduled task queued for local execution."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func completeProcess(_ processID: UUID) async {
        guard
            let process = backgroundProcesses.first(where: { $0.id == processID }),
            let runID = process.linkedRunID
        else {
            return
        }

        do {
            try await updateRun(runID: runID, transition: .succeeded, note: "Marked complete from Dispatch.")
            try await refresh()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func failProcess(_ processID: UUID) async {
        guard
            let process = backgroundProcesses.first(where: { $0.id == processID }),
            let runID = process.linkedRunID
        else {
            return
        }

        do {
            try await updateRun(runID: runID, transition: .failed, note: "Marked failed from Dispatch.")
            try await refresh()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func projectSchedules(_ projectID: UUID) -> [ScheduledTask] {
        schedules.filter { $0.taskSpec.projectID == projectID }
            .sorted { lhs, rhs in
                if lhs.enabled != rhs.enabled {
                    return lhs.enabled && !rhs.enabled
                }
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    func projectConversations(_ projectID: UUID) -> [ConversationThread] {
        conversations.filter { $0.projectID == projectID }
            .sorted { lhs, rhs in
                if lhs.lastActivityAt != rhs.lastActivityAt {
                    return lhs.lastActivityAt > rhs.lastActivityAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    func dispatchConversations() -> [ConversationThread] {
        conversations.filter { conversation in
            let conversationRuns = runsForConversation(conversation)
            if conversationRuns.isEmpty == false {
                return conversationRuns.contains(where: { $0.scheduledTaskID == nil })
            }
            return conversation.sourceScheduleID == nil
        }
        .sorted { lhs, rhs in
            if lhs.lastActivityAt != rhs.lastActivityAt {
                return lhs.lastActivityAt > rhs.lastActivityAt
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    var selectedDispatchConversation: ConversationThread? {
        if let dispatchSelectedConversationID,
           let conversation = conversations.first(where: { $0.id == dispatchSelectedConversationID }) {
            return conversation
        }
        return dispatchConversations().first
    }

    func projectProcesses(_ projectID: UUID) -> [BackgroundProcessRecord] {
        backgroundProcesses.filter { $0.projectID == projectID }
            .sorted(by: processSort)
    }

    func dispatchProcesses() -> [BackgroundProcessRecord] {
        backgroundProcesses.filter { process in
            guard let runID = process.linkedRunID else {
                return true
            }
            return runs.first(where: { $0.id == runID })?.scheduledTaskID == nil
        }
        .sorted(by: processSort)
    }

    func globalRunningProcesses() -> [BackgroundProcessRecord] {
        backgroundProcesses.sorted(by: processSort)
    }

    func projectArtifacts(_ projectID: UUID) -> [ArtifactRecord] {
        artifacts.filter { $0.projectID == projectID }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    func conversation(with conversationID: UUID) -> ConversationThread? {
        conversations.first { $0.id == conversationID }
    }

    func conversationProject(_ conversation: ConversationThread) -> Project? {
        projects.first { $0.id == conversation.projectID }
    }

    func conversationRun(_ conversation: ConversationThread) -> TaskRun? {
        let conversationRuns = runsForConversation(conversation)
        if let activeRun = conversationRuns.first(where: { isRunInFlight($0.state) }) {
            return activeRun
        }
        if let sourceRunID = conversation.sourceRunID,
           let sourceRun = conversationRuns.first(where: { $0.id == sourceRunID }) {
            return sourceRun
        }
        return conversationRuns.first
    }

    func conversationSchedule(_ conversation: ConversationThread) -> ScheduledTask? {
        if let scheduleID = conversation.sourceScheduleID {
            return schedules.first { $0.id == scheduleID }
        }
        if let run = conversationRun(conversation), let scheduledTaskID = run.scheduledTaskID {
            return schedules.first { $0.id == scheduledTaskID }
        }
        return nil
    }

    func conversationArtifacts(_ conversation: ConversationThread) -> [ArtifactRecord] {
        if conversation.isRecoveredImport {
            return []
        }
        let runIDs = Set(conversation.runIDs)
        if runIDs.isEmpty == false {
            return artifacts
                .filter { runIDs.contains($0.runID) }
                .sorted { $0.updatedAt > $1.updatedAt }
        }
        if let scheduleID = conversation.sourceScheduleID {
            let runIDs = Set(scheduleRuns(scheduleID).map(\.id))
            return artifacts
                .filter { runIDs.contains($0.runID) }
                .sorted { $0.updatedAt > $1.updatedAt }
        }
        return []
    }

    func conversationEvents(_ conversation: ConversationThread) -> [AgentEvent] {
        if conversation.isRecoveredImport {
            return []
        }
        let runIDs = Set(conversation.runIDs)
        if runIDs.isEmpty == false {
            return events
                .filter { event in
                    if let runID = event.runID {
                        return runIDs.contains(runID)
                    }
                    return false
                }
                .sorted { $0.timestamp < $1.timestamp }
        }
        if let scheduleID = conversation.sourceScheduleID {
            let runIDs = Set(scheduleRuns(scheduleID).map(\.id))
            return events
                .filter { event in
                    if let runID = event.runID {
                        return runIDs.contains(runID)
                    }
                    return event.projectID == conversation.projectID
                }
                .sorted { $0.timestamp < $1.timestamp }
        }
        return []
    }

    func openArtifact(_ artifact: ArtifactRecord) {
        NSWorkspace.shared.open(artifact.fileURL)
    }

    func revealArtifact(_ artifact: ArtifactRecord) {
        NSWorkspace.shared.activateFileViewerSelecting([artifact.fileURL])
    }

    func scheduleRuns(_ scheduleID: UUID) -> [TaskRun] {
        runs.filter { $0.scheduledTaskID == scheduleID }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.createdAt > rhs.createdAt
            }
    }

    func recoveredScheduleConversations(_ scheduleID: UUID) -> [ConversationThread] {
        conversations.filter { $0.sourceScheduleID == scheduleID && $0.isRecoveredImport }
            .sorted { lhs, rhs in
                if lhs.lastActivityAt != rhs.lastActivityAt {
                    return lhs.lastActivityAt > rhs.lastActivityAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    func projectName(for projectID: UUID) -> String {
        projects.first(where: { $0.id == projectID })?.name ?? "Project"
    }

    func workspaceBookmarks(for project: Project) -> [WorkspaceBookmark] {
        project.bookmarks
    }

    func selectedWorkspaceBookmark(for project: Project) -> WorkspaceBookmark? {
        if let selectedBookmarkID = workspaceSelectionByProjectID[project.id],
           let bookmark = project.bookmarks.first(where: { $0.id == selectedBookmarkID }) {
            return bookmark
        }
        return project.bookmarks.first
    }

    func workspaceLabel(for project: Project) -> String {
        let displayPath = selectedWorkspaceBookmark(for: project)?.displayPath ?? "No folder"
        return displayPath.components(separatedBy: "/").last ?? displayPath
    }

    func selectWorkspaceBookmark(_ bookmarkID: UUID, for projectID: UUID) {
        workspaceSelectionByProjectID[projectID] = bookmarkID
    }

    func attachFolder(to projectID: UUID) async {
        guard let store, let index = projects.firstIndex(where: { $0.id == projectID }) else {
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Attach Folder"
        panel.message = "Choose a workspace folder for this project."

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            let bookmarkData = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            var project = projects[index]
            let bookmark = WorkspaceBookmark(
                displayPath: url.path,
                bookmarkData: bookmarkData,
                isSecurityScoped: bookmarkData != nil
            )
            project.bookmarks.append(bookmark)
            project.updatedAt = Date()
            try await store.save(project: project)
            workspaceSelectionByProjectID[projectID] = bookmark.id
            try await refresh()
            statusMessage = "Attached \(url.lastPathComponent) to \(project.name)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func saveGeneralSystemInstructions(_ text: String) async {
        guard let store else {
            return
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var configuration = appConfiguration
        configuration.generalSystemInstructions = trimmed.isEmpty ? AppConfiguration.defaultGeneralSystemInstructions : trimmed
        configuration.updatedAt = Date()

        do {
            try await store.save(appConfiguration: configuration)
            try await refresh()
            statusMessage = "Saved general system instructions."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func updateProjectInstructions(projectID: UUID, text: String) async {
        guard let store, let index = projects.firstIndex(where: { $0.id == projectID }) else {
            return
        }

        var project = projects[index]
        project.instructions = text.trimmingCharacters(in: .whitespacesAndNewlines)
        project.updatedAt = Date()

        do {
            try await store.save(project: project)
            try await refresh()
            statusMessage = "Updated project instructions for \(project.name)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func connectCodexAccount() async {
        codexLoginPollingTask?.cancel()
        codexLoginInProgress = true
        do {
            try await CodexCLI.shared.openLoginInTerminal()
            statusMessage = "Finish ChatGPT sign-in in Terminal. Codex Cowork will refresh automatically."
            startCodexLoginPolling()
        } catch {
            codexLoginInProgress = false
            statusMessage = error.localizedDescription
        }
    }

    func refreshCodexAccountStatus(closeSheetOnSuccess: Bool = false) async {
        do {
            try await refresh()
            if codexAccount.isLoggedIn {
                codexLoginInProgress = false
                codexLoginPollingTask?.cancel()
                codexLoginPollingTask = nil
                if closeSheetOnSuccess {
                    accountSheetPresented = false
                }
                statusMessage = "Connected to ChatGPT and refreshed the Codex runtime."
            } else if closeSheetOnSuccess {
                statusMessage = "Codex runtime refreshed. If sign-in just completed, wait a moment or click Refresh again."
            } else {
                statusMessage = "Refreshed Codex runtime state."
            }
        } catch {
            codexLoginInProgress = false
            statusMessage = error.localizedDescription
        }
    }

    func dismissAccountSheet() {
        codexLoginPollingTask?.cancel()
        codexLoginPollingTask = nil
        codexLoginInProgress = false
        accountSheetPresented = false
    }

    func openCodexApp() async {
        do {
            try await CodexCLI.shared.openCodexApp()
            statusMessage = "Opened Codex."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func installCompatibleExtensionInCodex(_ compatibleExtension: CompatibleExtension) async {
        do {
            let installedName = try await CodexCLI.shared.installCompatibleExtension(compatibleExtension)
            try await refresh()
            statusMessage = "Installed \(compatibleExtension.displayName) in Codex as \(installedName)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func addCodexMarketplace(source: String, ref: String = "", sparsePath: String = "") async {
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedSource.isEmpty == false else {
            statusMessage = "Enter a marketplace source before adding it."
            return
        }

        do {
            try await CodexCLI.shared.addMarketplace(
                source: trimmedSource,
                ref: trimmedInstructionText(ref),
                sparsePath: trimmedInstructionText(sparsePath)
            )
            try await refresh()
            statusMessage = "Added marketplace \(trimmedSource)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func upgradeCodexMarketplace(_ marketplaceName: String? = nil) async {
        do {
            try await CodexCLI.shared.upgradeMarketplace(named: marketplaceName)
            try await refresh()
            statusMessage = marketplaceName == nil ? "Upgraded all configured marketplaces." : "Upgraded \(marketplaceName!)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func removeCodexMarketplace(_ marketplaceName: String) async {
        do {
            try await CodexCLI.shared.removeMarketplace(named: marketplaceName)
            try await refresh()
            statusMessage = "Removed marketplace \(marketplaceName)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func addCodexMCPServer(_ draft: CodexMCPDraft) async {
        do {
            try await CodexCLI.shared.addMCPServer(draft)
            try await refresh()
            statusMessage = "Added MCP server to Codex."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func removeCodexMCPServer(named name: String) async {
        do {
            try await CodexCLI.shared.removeMCPServer(named: name)
            try await refresh()
            statusMessage = "Removed Codex MCP server \(name)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func validateCodexMCPServers() async {
        guard codexAccount.isInstalled else {
            statusMessage = "Install Codex before validating MCP servers."
            return
        }

        mcpValidationInProgress = true
        defer { mcpValidationInProgress = false }

        do {
            let configurations = try await CodexCLI.shared.mcpServerConfigurations()
            guard configurations.isEmpty == false else {
                mcpValidationResults = []
                lastMCPValidationAt = Date()
                statusMessage = "No Codex MCP servers are configured yet."
                return
            }

            let validator = MCPValidator(clientName: "Codex Cowork", clientVersion: "1.0")
            let results = await validator.validateAll(configurations)
            mcpValidationResults = results
            lastMCPValidationAt = Date()

            let healthyCount = results.filter { $0.status == .healthy }.count
            let warningCount = results.filter { $0.status == .warning }.count
            let failedCount = results.filter { $0.status == .failed }.count
            statusMessage = "Validated \(results.count) MCP server(s): \(healthyCount) healthy, \(warningCount) warning, \(failedCount) failed."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func revealBrowserExtension() {
        let extensionURL = projectRootURL()
            .appendingPathComponent("Extensions", isDirectory: true)
            .appendingPathComponent("CodexCoworkChrome", isDirectory: true)
        NSWorkspace.shared.activateFileViewerSelecting([extensionURL])
    }

    func openBrowserExtensionGuide() {
        let guideURL = projectRootURL()
            .appendingPathComponent("Extensions", isDirectory: true)
            .appendingPathComponent("CodexCoworkChrome", isDirectory: true)
            .appendingPathComponent("README.md")
        NSWorkspace.shared.open(guideURL)
    }

    private func startCodexLoginPolling() {
        codexLoginPollingTask?.cancel()
        codexLoginPollingTask = Task { [weak self] in
            guard let self else {
                return
            }

            for _ in 0..<90 {
                if Task.isCancelled {
                    return
                }

                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled {
                    return
                }

                let snapshot = await CodexCLI.shared.snapshot()
                if Task.isCancelled {
                    return
                }

                self.codexAccount = snapshot.account
                self.codexMCPServers = snapshot.mcpServers
                self.codexMarketplaces = snapshot.marketplaces
                self.codexPlugins = snapshot.plugins
                self.codexWarnings = snapshot.warnings

                if snapshot.account.isLoggedIn {
                    do {
                        try await self.refresh()
                    } catch {
                        self.statusMessage = error.localizedDescription
                    }
                    self.codexLoginInProgress = false
                    self.accountSheetPresented = false
                    self.codexLoginPollingTask = nil
                    self.statusMessage = "Connected to ChatGPT and refreshed the Codex runtime."
                    return
                }
            }

            self.codexLoginInProgress = false
            self.codexLoginPollingTask = nil
            self.statusMessage = "Sign-in window opened. If you already completed login, click Refresh."
        }
    }

    func showScheduleComposer(for projectID: UUID? = nil) {
        scheduleDraftProjectID = projectID ?? selectedProject?.id ?? pinnedProjects.first?.id ?? projects.first?.id
        scheduleDraftName = ""
        scheduleDraftObjective = ""
        scheduleDraftSystemInstructions = ""
        scheduleDraftCadenceKind = .daily
        scheduleDraftHour = 9
        scheduleDraftMinute = 0
        scheduleDraftWeekdays = Set([2])
        scheduleDraftMonthDay = 1
        scheduleComposerPresented = true
    }

    func createScheduleFromDraft() async {
        guard let store else {
            return
        }
        guard let projectID = scheduleDraftProjectID else {
            statusMessage = "Pick a project before creating a schedule."
            return
        }

        let objective = scheduleDraftObjective.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !objective.isEmpty else {
            statusMessage = "Describe what the scheduled task should do."
            return
        }

        let now = Date()
        let taskSpec = TaskSpec(
            objective: objective,
            projectID: projectID,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileSearch, .fileWrite, .fileEdit, .shellExec, .git, .browserDOM, .accessibility, .reasoning],
            disallowedActions: [],
            systemInstructions: trimmedInstructionText(scheduleDraftSystemInstructions),
            outputContract: "Run on schedule, summarize what happened, and attach any local artifacts created on this Mac.",
            preferredModelName: normalizedPreferredModelName(selectedModelName),
            requestedMode: composerMode.rawValue,
            rollbackPreference: .gitAware,
            createdAt: now
        )

        let name = scheduleDraftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? processTitle(for: objective)
            : scheduleDraftName.trimmingCharacters(in: .whitespacesAndNewlines)

        let cadence: ScheduleCadence
        switch scheduleDraftCadenceKind {
        case .daily:
            cadence = .daily(hour: scheduleDraftHour, minute: scheduleDraftMinute, timeZoneIdentifier: TimeZone.current.identifier)
        case .weekly:
            let weekdays = scheduleDraftWeekdays.isEmpty ? [2] : Array(scheduleDraftWeekdays).sorted()
            cadence = .weekly(weekdays: weekdays, hour: scheduleDraftHour, minute: scheduleDraftMinute, timeZoneIdentifier: TimeZone.current.identifier)
        case .monthly:
            cadence = .monthly(monthDays: [max(1, min(28, scheduleDraftMonthDay))], hour: scheduleDraftHour, minute: scheduleDraftMinute, timeZoneIdentifier: TimeZone.current.identifier)
        }

        var scheduledTask = ScheduledTask(
            name: name,
            taskSpec: taskSpec,
            cadence: cadence,
            powerPolicy: .bestEffort,
            wakeLeadTime: 0,
            catchUpPolicy: .runImmediately(maximumLateness: 3600),
            maxRuntime: 1800,
            idempotencyKey: safeFileStem(name),
            replayPolicy: .retryLatest,
            maxConcurrency: 1,
            retryBudget: 1,
            enabled: true,
            nextFireAt: nil,
            sourceDescription: objective,
            createdAt: now,
            updatedAt: now
        )
        scheduledTask.nextFireAt = schedulerEngine.nextFireDate(for: scheduledTask, after: now)

        do {
            try await store.save(taskSpec: taskSpec)
            try await store.save(scheduledTask: scheduledTask)
            scheduleComposerPresented = false
            try await refresh()
            showScheduledTask(scheduledTask.id)
            statusMessage = "Created scheduled task \(name)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func openRunConversation(_ runID: UUID) {
        guard let run = runs.first(where: { $0.id == runID }) else {
            return
        }
        openConversation(threadID(for: run))
    }

    func reply(in conversationID: UUID, prompt: String) async {
        guard let conversation = conversation(with: conversationID) else {
            statusMessage = "The thread could not be found."
            return
        }

        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            statusMessage = "Write a message before sending it."
            return
        }

        guard conversation.sourceRunID != nil else {
            statusMessage = "This thread is read-only for now. Start a run from the project or scheduled task page instead."
            return
        }

        do {
            _ = try await enqueueManualTask(
                prompt: trimmedPrompt,
                projectID: conversation.projectID,
                threadID: conversation.id,
                preferredModelName: selectedModelName,
                requestedMode: composerMode.rawValue
            )
            try await refresh()
            activeProjectID = conversation.projectID
            activeConversationID = conversation.id
            if activePage == .dispatch {
                dispatchSelectedConversationID = conversation.id
            } else {
                activePage = .conversation(conversation.id)
            }
            statusMessage = "Reply queued in this thread."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func createProject() async {
        guard let store else {
            return
        }

        let now = Date()
        let existingNames = Set(projects.map(\.name))
        var ordinal = projects.count + 1
        var name = "New Project \(ordinal)"
        while existingNames.contains(name) {
            ordinal += 1
            name = "New Project \(ordinal)"
        }

        let project = Project(
            name: name,
            instructions: "Describe what this project should do, what tools it can use, and what good output looks like.",
            memorySummary: "Fresh local workspace.",
            createdAt: now,
            updatedAt: now
        )

        do {
            try await store.save(project: project)
            try await refresh()
            selectProject(project.id)
            composerFocusNonce = UUID()
            statusMessage = "Created \(name)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func importClaude(into store: LocalStore) async throws -> ClaudeCoworkImportSummary {
        isImporting = true
        defer { isImporting = false }

        let importer = ClaudeCoworkImporter()
        let summary = try await importer.importAll(into: store)
        lastImportSummary = summary
        return summary
    }

    private func startSchedulerLoopIfNeeded() {
        guard schedulerLoopTask == nil else {
            return
        }

        schedulerLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollDueSchedules()
                try? await Task.sleep(nanoseconds: self?.schedulerPollIntervalNanoseconds ?? 20_000_000_000)
            }
        }
    }

    private func startExecutorLoopIfNeeded() {
        guard executorLoopTask == nil else {
            return
        }

        executorLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollRunnableRuns()
                try? await Task.sleep(nanoseconds: self?.executorPollIntervalNanoseconds ?? 4_000_000_000)
            }
        }
    }

    private func pollDueSchedules() async {
        guard keepAwakeEnabled, let store else {
            return
        }

        do {
            let now = Date()
            let dueTasks = try await store.dueScheduledTasks(asOf: now)
            guard !dueTasks.isEmpty else {
                return
            }

            var queuedCount = 0
            for task in dueTasks {
                let evaluation = schedulerEngine.evaluate(task: task, now: now)
                switch evaluation.action {
                case let .runNow(occurrence):
                    let run = try await enqueueScheduledRun(
                        for: task,
                        fireDate: occurrence.fireDate,
                        idempotencyToken: occurrence.idempotencyToken,
                        trigger: "scheduler_poll",
                        nextFireDate: evaluation.nextFireDate
                    )
                    if run != nil {
                        queuedCount += 1
                    }
                case .wait, .exhausted:
                    if evaluation.nextFireDate != task.nextFireAt {
                        var updatedTask = task
                        updatedTask.nextFireAt = evaluation.nextFireDate
                        updatedTask.updatedAt = now
                        try await store.save(scheduledTask: updatedTask)
                    }
                }
            }

            if queuedCount > 0 {
                try await refresh()
                statusMessage = "Queued \(queuedCount) scheduled task(s) for local execution."
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func pollRunnableRuns() async {
        let nextRun = runs
            .filter { $0.state == .planning }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt < rhs.updatedAt
                }
                return lhs.createdAt < rhs.createdAt
            }
            .first

        guard let nextRun else {
            return
        }

        await executeRun(nextRun.id)
    }

    private func enqueueManualTask(
        prompt: String,
        projectID: UUID,
        threadID: UUID? = nil,
        systemInstructions: String = "",
        preferredModelName: String? = nil,
        requestedMode: String? = nil
    ) async throws -> TaskRun {
        guard let store else {
            throw CocoaError(.fileNoSuchFile)
        }

        let now = Date()
        let taskSpec = TaskSpec(
            objective: prompt,
            projectID: projectID,
            autonomyMode: .assisted,
            allowedTools: [.fileRead, .fileSearch, .fileWrite, .fileEdit, .shellExec, .git, .browserDOM, .accessibility, .reasoning],
            disallowedActions: [],
            systemInstructions: trimmedInstructionText(systemInstructions),
            outputContract: "Mode: \(composerMode.rawValue). Preferred model: \(selectedModelName). Return a concise execution summary and attach any artifacts produced on this Mac.",
            preferredModelName: normalizedPreferredModelName(preferredModelName),
            requestedMode: requestedMode,
            rollbackPreference: .gitAware,
            createdAt: now
        )
        try await store.save(taskSpec: taskSpec)

        var run = TaskRun(
            taskSpecID: taskSpec.id,
            scheduledTaskID: nil,
            threadID: threadID,
            state: .queued,
            summary: prompt,
            createdAt: now,
            updatedAt: now
        )
        try run.transition(
            to: .planning,
            at: now,
            summary: prompt
        )
        try await store.save(run: run)

        try await store.append(
            event: AgentEvent(
                kind: .runStateChanged,
                message: "Manual workspace task queued in Dispatch.",
                projectID: projectID,
                runID: run.id,
                metadata: [
                    "source": threadID == nil ? "workspace_composer" : "thread_reply",
                    "mode": composerMode.rawValue,
                    "model": selectedModelName,
                    "thread_id": threadID?.uuidString ?? "",
                ],
                timestamp: now
            )
        )

        return run
    }

    private func enqueueScheduledRun(
        for task: ScheduledTask,
        fireDate: Date,
        idempotencyToken: String,
        trigger: String,
        nextFireDate: Date?
    ) async throws -> TaskRun? {
        guard let store else {
            throw CocoaError(.fileNoSuchFile)
        }

        if runs.contains(where: { $0.idempotencyToken == idempotencyToken }) {
            return nil
        }

        let now = Date()
        var updatedTask = task
        updatedTask.lastPlannedFireAt = fireDate
        updatedTask.nextFireAt = nextFireDate
        updatedTask.updatedAt = now
        try await store.save(scheduledTask: updatedTask)

        var run = TaskRun(
            taskSpecID: task.taskSpec.id,
            scheduledTaskID: task.id,
            state: .queued,
            idempotencyToken: idempotencyToken,
            summary: task.taskSpec.objective,
            createdAt: now,
            updatedAt: now
        )
        try run.transition(
            to: .planning,
            at: now,
            summary: task.taskSpec.objective
        )
        try await store.save(run: run)

        try await store.append(
            event: AgentEvent(
                kind: .scheduledRunQueued,
                message: "Scheduled task queued for local execution.",
                projectID: task.taskSpec.projectID,
                runID: run.id,
                metadata: [
                    "schedule_id": task.id.uuidString,
                    "fire_date": fireDate.formatted(date: .numeric, time: .standard),
                    "trigger": trigger,
                ],
                timestamp: now
            )
        )

        return run
    }

    private func updateRun(runID: UUID, transition targetState: RunState, note: String) async throws {
        guard let store, let runIndex = runs.firstIndex(where: { $0.id == runID }) else {
            return
        }

        var run = runs[runIndex]
        let now = Date()

        switch targetState {
        case .succeeded:
            if run.state == .queued {
                try run.transition(to: .planning, at: now, summary: run.summary)
            }
            if run.state == .planning || run.state == .awaitingApproval || run.state == .blocked {
                try run.transition(to: .running, at: now, summary: run.summary)
            }
            if run.state == .running {
                try run.transition(to: .succeeded, at: now, summary: run.summary)
            }
        case .failed:
            if run.state == .queued {
                try run.transition(to: .planning, at: now, summary: run.summary)
            }
            if run.state == .planning || run.state == .awaitingApproval {
                try run.transition(to: .failed, at: now, summary: run.summary, failureSummary: note)
            } else if run.state == .running || run.state == .blocked {
                try run.transition(to: .failed, at: now, summary: run.summary, failureSummary: note)
            }
        default:
            break
        }

        try await store.save(run: run)

        let projectID = taskSpecs.first(where: { $0.id == run.taskSpecID })?.projectID
        try await store.append(
            event: AgentEvent(
                kind: .runStateChanged,
                message: note,
                projectID: projectID,
                runID: run.id,
                metadata: [
                    "state": run.state.rawValue,
                ],
                timestamp: now
            )
        )
    }

    private func executeRun(_ runID: UUID) async {
        guard
            let store,
            let currentRun = runs.first(where: { $0.id == runID }),
            let taskSpec = taskSpecs.first(where: { $0.id == currentRun.taskSpecID }),
            let project = projects.first(where: { $0.id == taskSpec.projectID })
        else {
            return
        }

        var run = currentRun
        let startTime = Date()

        do {
            if run.state == .queued {
                try run.transition(to: .planning, at: startTime, summary: run.summary)
            }
            if run.state == .planning || run.state == .awaitingApproval || run.state == .blocked {
                try run.transition(to: .running, at: startTime, summary: run.summary)
            }

            try await store.save(run: run)
            try await store.append(
                event: AgentEvent(
                    kind: .runStateChanged,
                    message: "Execution runtime started this task.",
                    projectID: project.id,
                    runID: run.id,
                    metadata: ["executor": codexAccount.isLoggedIn ? "codex_cli" : "local"],
                    timestamp: startTime
                )
            )
            try await refresh()

            let planMessages = executionPlanMessages(for: taskSpec, project: project)
            for (index, message) in planMessages.enumerated() {
                try await store.append(
                    event: AgentEvent(
                        kind: .toolInvocationRequested,
                        message: message,
                        projectID: project.id,
                        runID: run.id,
                        metadata: ["executor": "local"],
                        timestamp: Date()
                    )
                )
                if index < planMessages.count - 1 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                }
            }
            try await refresh()

            let result = try await performExecution(run: run, taskSpec: taskSpec, project: project)
            let finishTime = Date()
            run = runs.first(where: { $0.id == runID }) ?? run
            if run.state == .planning {
                try run.transition(to: .running, at: finishTime, summary: result.summary)
            }
            if run.state == .running {
                try run.transition(to: .succeeded, at: finishTime, summary: result.summary)
            }

            try await store.save(run: run)
            try await store.append(
                event: AgentEvent(
                    kind: .runStateChanged,
                    message: result.summary,
                    projectID: project.id,
                    runID: run.id,
                    metadata: [
                        "artifact": result.artifactURL.lastPathComponent,
                        "recipe": result.recipe,
                    ],
                    timestamp: finishTime
                )
            )
            try await refresh()
        } catch {
            do {
                let failureTime = Date()
                run = runs.first(where: { $0.id == runID }) ?? run
                if run.state == .planning {
                    try run.transition(to: .running, at: failureTime, summary: run.summary)
                }
                if run.state == .running || run.state == .blocked || run.state == .awaitingApproval {
                    try run.transition(
                        to: .failed,
                        at: failureTime,
                        summary: run.summary,
                        failureSummary: error.localizedDescription
                    )
                }
                try await store.save(run: run)
                try await store.append(
                    event: AgentEvent(
                        kind: .runStateChanged,
                        message: "Execution runtime failed: \(error.localizedDescription)",
                        projectID: project.id,
                        runID: run.id,
                        metadata: ["executor": codexAccount.isLoggedIn ? "codex_cli" : "local"],
                        timestamp: failureTime
                    )
                )
                try await refresh()
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func performExecution(
        run: TaskRun,
        taskSpec: TaskSpec,
        project: Project
    ) async throws -> LocalExecutionResult {
        if codexAccount.isInstalled && codexAccount.isLoggedIn {
            do {
                return try await performCodexExecution(run: run, taskSpec: taskSpec, project: project)
            } catch {
                guard let store else {
                    throw error
                }
                try await store.append(
                    event: AgentEvent(
                        kind: .diagnostic,
                        message: "Codex runtime failed. Falling back to the local deterministic executor.",
                        projectID: project.id,
                        runID: run.id,
                        metadata: ["error": error.localizedDescription],
                        timestamp: Date()
                    )
                )
            }
        }

        return try await performLocalExecution(run: run, taskSpec: taskSpec, project: project)
    }

    private func performCodexExecution(
        run: TaskRun,
        taskSpec: TaskSpec,
        project: Project
    ) async throws -> LocalExecutionResult {
        guard let store else {
            throw CocoaError(.fileNoSuchFile)
        }

        let artifactDirectory = try await store.artifactDirectory(for: run.id)
        let artifactURL = artifactDirectory.appendingPathComponent("\(safeFileStem(processTitle(for: taskSpec.objective))).md")
        let workspaceURL = resolvedWorkspaceURL(for: project)
        let additionalDirectories = project.bookmarks.dropFirst().map { URL(fileURLWithPath: NSString(string: $0.displayPath).expandingTildeInPath, isDirectory: true) }
        let executionPrompt = codexExecutionPrompt(for: taskSpec, project: project, run: run)
        let result = try await CodexCLI.shared.executeTask(
            prompt: executionPrompt,
            modelName: normalizedPreferredModelName(taskSpec.preferredModelName ?? selectedModelName),
            workingDirectory: workspaceURL,
            additionalDirectories: additionalDirectories,
            includeUserConfig: true
        )

        let transcriptLines = result.transcriptEvents.map { "- \($0)" }.joined(separator: "\n")
        let warningLines = result.warnings
            .filter { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            .map { "- \($0)" }
            .joined(separator: "\n")
        let artifactContents = """
        # Codex Runtime Result

        ## Objective
        \(taskSpec.objective)

        ## Project
        \(project.name)

        ## General system instructions
        \(appConfiguration.generalSystemInstructions.trimmingCharacters(in: .whitespacesAndNewlines))

        ## Project instructions
        \(project.instructions.trimmingCharacters(in: .whitespacesAndNewlines))

        ## Task-specific system instructions
        \(taskSpec.systemInstructions?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? taskSpec.systemInstructions!.trimmingCharacters(in: .whitespacesAndNewlines) : "None")

        ## Codex final response
        \(result.finalMessage)

        ## Codex runtime timeline
        \(transcriptLines.isEmpty ? "- No JSONL timeline events were captured." : transcriptLines)

        ## Runtime warnings
        \(warningLines.isEmpty ? "- None" : warningLines)
        """

        try artifactContents.write(to: artifactURL, atomically: true, encoding: .utf8)

        for transcriptEvent in result.transcriptEvents {
            try await store.append(
                event: AgentEvent(
                    kind: .toolInvocationRequested,
                    message: transcriptEvent,
                    projectID: project.id,
                    runID: run.id,
                    metadata: ["executor": "codex_cli"],
                    timestamp: Date()
                )
            )
        }

        for warning in result.warnings.prefix(8) {
            try await store.append(
                event: AgentEvent(
                    kind: .diagnostic,
                    message: warning,
                    projectID: project.id,
                    runID: run.id,
                    metadata: ["executor": "codex_cli"],
                    timestamp: Date()
                )
            )
        }

        return LocalExecutionResult(
            summary: "Codex completed a live run for \(project.name).",
            artifactURL: artifactURL,
            recipe: "codex_cli"
        )
    }

    private func performLocalExecution(
        run: TaskRun,
        taskSpec: TaskSpec,
        project: Project
    ) async throws -> LocalExecutionResult {
        guard let store else {
            throw CocoaError(.fileNoSuchFile)
        }

        let recipe = executionRecipe(for: taskSpec)
        let artifactDirectory = try await store.artifactDirectory(for: run.id)
        let artifactURL = artifactDirectory.appendingPathComponent("\(safeFileStem(processTitle(for: taskSpec.objective))).md")
        let rendered: RenderedLocalArtifact

        switch recipe {
        case let .shell(command):
            rendered = RenderedLocalArtifact(
                content: try renderShellExecutionReport(
                    command: command,
                    taskSpec: taskSpec,
                    project: project
                ),
                summary: "Captured shell output for \(project.name)."
            )
        case let .arxivResearch(query):
            rendered = RenderedLocalArtifact(
                content: try await renderArxivResearchReport(
                    query: query,
                    taskSpec: taskSpec,
                    project: project
                ),
                summary: "Prepared a research brief for \(project.name)."
            )
        case let .communicationDraft(kind):
            rendered = renderCommunicationDraftReport(
                taskSpec: taskSpec,
                project: project,
                kind: kind
            )
        case .connectorDiagnostic:
            rendered = RenderedLocalArtifact(
                content: renderConnectorDiagnosticReport(taskSpec: taskSpec, project: project),
                summary: "Prepared an automation diagnosis for \(project.name)."
            )
        case .workspaceDigest:
            rendered = RenderedLocalArtifact(
                content: renderWorkspaceDigest(taskSpec: taskSpec, project: project),
                summary: "Prepared a local automation report for \(project.name)."
            )
        }

        try rendered.content.write(to: artifactURL, atomically: true, encoding: .utf8)
        return LocalExecutionResult(
            summary: rendered.summary,
            artifactURL: artifactURL,
            recipe: recipe.label
        )
    }

    private func executionRecipe(for taskSpec: TaskSpec) -> LocalExecutionRecipe {
        let objective = taskSpec.objective
        let lowered = communicationSourceText(for: taskSpec)
        if lowered.hasPrefix("shell:") {
            let command = objective.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .shell(command: command)
        }

        if lowered.contains("arxiv") || lowered.contains("research radar") || (lowered.contains("paper") && lowered.contains("research")) {
            return .arxivResearch(query: researchQuery(from: objective))
        }

        if lowered.contains("interview") && (lowered.contains("draft a response") || lowered.contains("draft reply") || lowered.contains("shubha pant")) {
            return .communicationDraft(kind: .interviewPrep)
        }

        if lowered.contains("compose contextual emails")
            || lowered.contains("research outreach emails")
            || lowered.contains("initial/follow-up/grad student")
            || lowered.contains("max 3 emails per session")
        {
            return .communicationDraft(kind: .outreachBatch)
        }

        if lowered.contains("follow-up") || lowered.contains("followup") {
            return .communicationDraft(kind: .followUp)
        }

        if lowered.contains("outreach") {
            return .communicationDraft(kind: .outreachBatch)
        }

        let communicationKeywords = [
            "gmail", "email", "reply", "draft", "recruiter", "send via school gmail",
        ]
        if communicationKeywords.contains(where: lowered.contains) {
            return .communicationDraft(kind: .replyDraft)
        }

        let connectorKeywords = [
            "slack", "google drive", "gdrive", "calendar",
            "chrome", "browser", "spreadsheet", "excel", "powerpoint",
            "linkedin", "website", "web", "log in", "login",
            "download", "upload", "apply online",
        ]
        if connectorKeywords.contains(where: lowered.contains) {
            return .connectorDiagnostic
        }

        return .workspaceDigest
    }

    private func renderShellExecutionReport(
        command: String,
        taskSpec: TaskSpec,
        project: Project
    ) throws -> String {
        let workingDirectory = resolvedWorkspaceURL(for: project)
        let output = try runShellCommand(command, workingDirectory: workingDirectory)
        return """
        # Local Shell Task Report

        ## Objective
        \(taskSpec.objective)

        ## Project
        \(project.name)

        ## Working directory
        \(workingDirectory?.path ?? "No workspace attached")

        ## Command
        `\(command)`

        ## Output
        ```text
        \(output.trimmingCharacters(in: .whitespacesAndNewlines))
        ```
        """
    }

    private func renderConnectorDiagnosticReport(taskSpec: TaskSpec, project: Project) -> String {
        let mcpSummary = compatibleExtensions
            .prefix(6)
            .map { "- \($0.displayName): \($0.launchCommand ?? "review required")" }
            .joined(separator: "\n")
        let folderSummary = workspaceSnapshotLines(for: project).joined(separator: "\n")

        return """
        # Automation Diagnosis

        ## Objective
        \(taskSpec.objective)

        ## Why this run produced a diagnosis instead of a finished action
        This task appears to depend on a connector, browser workflow, or authenticated desktop app that is not yet wired into the native local executor.

        ## Intended tool order
        1. Deterministic local tools
        2. Browser automation
        3. Direct computer use
        4. General reasoning fallback

        ## Current local context
        \(folderSummary.isEmpty ? "No workspace folder attached." : folderSummary)

        ## Imported MCP servers
        \(mcpSummary.isEmpty ? "No compatible servers imported." : mcpSummary)

        ## Recommended next implementation step
        Add a real browser bridge or connector adapter for the service this task targets, then re-run the workflow with live authentication and artifact verification.
        """
    }

    private func renderCommunicationDraftReport(
        taskSpec: TaskSpec,
        project: Project,
        kind: CommunicationDraftKind
    ) -> RenderedLocalArtifact {
        let sourceText = taskSpec.outputContract.trimmingCharacters(in: .whitespacesAndNewlines)
        let recipient = inferredRecipient(for: taskSpec, kind: kind)
        let sender = inferredSender(for: taskSpec)
        let subject = inferredSubject(for: taskSpec, kind: kind)
        let organization = inferredOrganization(for: taskSpec)
        let verification = communicationVerificationChecklist(for: taskSpec, kind: kind)
        let executionBoundary = """
        ## Execution boundary
        This local run prepared draft content and a verification checklist. It did not access live Gmail, browser sessions, Supabase, or calendar state, so no email was actually sent or drafted in an external service.
        """

        switch kind {
        case .replyDraft:
            let body = """
            Hi \(recipient.salutationName),

            Thank you for the update regarding \(organization). I wanted to confirm that I received your message and I’m reviewing the details now. I’m still very interested and I’ll follow up promptly if there’s anything else you’d like from me in the meantime.

            Best,
            Atharva
            """

            let content = """
            # Reply Draft Ready

            ## Ready-to-send email
            To: \(recipient.displayLine)
            From: \(sender)
            Subject: \(subject)

            \(body)

            ## Objective
            \(taskSpec.objective)

            ## Imported workflow cues
            \(sourceText.isEmpty ? "No additional imported workflow instructions were available." : communicationCueSummary(from: sourceText))

            \(verification)

            \(executionBoundary)
            """

            return RenderedLocalArtifact(
                content: content,
                summary: "Prepared a reply draft for \(recipient.summaryLabel)."
            )
        case .followUp:
            let body = """
            Hi \(recipient.salutationName),

            I wanted to follow up on my earlier note about \(organization). I remain very interested and would appreciate any update when timing allows. If it would be easier, I’m happy to work around your schedule for next steps.

            Best,
            Atharva
            """

            let content = """
            # Follow-up Draft Ready

            ## Ready-to-send email
            To: \(recipient.displayLine)
            From: \(sender)
            Subject: \(subject)

            \(body)

            ## Objective
            \(taskSpec.objective)

            ## Follow-up guidance
            - Keep the message under 45 words if the live workflow requires it.
            - Lead with the original topic and avoid adding pressure.
            - Add one new concrete detail before sending if recent target activity is available.

            ## Imported workflow cues
            \(sourceText.isEmpty ? "No additional imported workflow instructions were available." : communicationCueSummary(from: sourceText))

            \(verification)

            \(executionBoundary)
            """

            return RenderedLocalArtifact(
                content: content,
                summary: "Prepared a follow-up draft for \(recipient.summaryLabel)."
            )
        case .outreachBatch:
            let initialDraft = """
            Hi \(recipient.salutationName),

            I’m Atharva Gupta, a Case Western student working on applied AI/ML systems. I’ve been reading about \(organization) and wanted to reach out because your work looks closely aligned with the kind of technically rigorous, translational research I want to contribute to. If it would be helpful, I’d be glad to share a concise background note and learn whether there may be a fit for a conversation.

            Best,
            Atharva
            """
            let followUpDraft = """
            Hi \(recipient.salutationName),

            Following up on my earlier note about \(organization). I recently continued building on my AI automation work and thought the overlap with your group’s interests might still be relevant. If helpful, I’d be glad to send a short summary and see whether there may be a fit for a brief conversation.

            Best,
            Atharva
            """
            let gradStudentDraft = """
            Hi \(recipient.salutationName),

            I’m reaching out because I’ve been learning more about \(organization) and your team’s research direction. I’m exploring opportunities where I can contribute to technically ambitious AI/ML work, and I’d appreciate any guidance on the best way to engage with the lab or team from a student perspective.

            Best,
            Atharva
            """

            let content = """
            # Outreach Draft Package

            ## Ready-to-send drafts
            ### Initial outreach
            To: \(recipient.displayLine)
            From: \(sender)
            Subject: \(subject)

            \(initialDraft)

            ### Follow-up variant
            Subject: Re: \(subject)

            \(followUpDraft)

            ### Graduate-student contact variant
            Subject: \(organization) research alignment

            \(gradStudentDraft)

            ## Dispatch notes
            - Max 3 emails per session.
            - Use the school account only where the imported workflow requires it.
            - Review the live recipient list and stop flags before sending.

            ## Imported workflow cues
            \(sourceText.isEmpty ? "No additional imported workflow instructions were available." : communicationCueSummary(from: sourceText))

            \(verification)

            \(executionBoundary)
            """

            return RenderedLocalArtifact(
                content: content,
                summary: "Prepared outreach draft templates for \(project.name)."
            )
        case .interviewPrep:
            let reply = """
            Hi \(recipient.salutationName),

            Thank you for the note about the Cisco Outshift interview. I’ve received the details and I’m reviewing everything carefully now. I appreciate the update and will follow up promptly if there is anything else you need from me in the meantime.

            Best,
            Atharva
            """

            let prepBrief = """
            ### Interview prep priorities
            - Rehearse a concise explanation of why Cisco Outshift’s product incubation model is appealing.
            - Prepare examples around AI/ML systems, orchestration, shipping under ambiguity, and cross-functional execution.
            - Review cloud-native AI infrastructure themes mentioned in the imported workflow, especially evaluation, serving, and Kubernetes-oriented deployment.
            - Prepare 3-5 questions about roadmap, product direction, and the team’s expectations for interns or early-career engineers.
            """

            let content = """
            # Interview Response Package

            ## Ready-to-send reply
            To: \(recipient.displayLine)
            From: \(sender)
            Subject: \(subject)

            \(reply)

            ## Interview prep brief
            \(prepBrief)

            ### Suggested action plan
            1. Re-read the recruiter email and extract the stage, role, and timeline.
            2. Confirm there are no calendar conflicts in the next two weeks.
            3. Review Outshift product themes and recent announcements before the call.
            4. Practice technical, behavioral, and role-specific answers in that order.

            ## Imported workflow cues
            \(sourceText.isEmpty ? "No additional imported workflow instructions were available." : communicationCueSummary(from: sourceText))

            \(verification)

            \(executionBoundary)
            """

            return RenderedLocalArtifact(
                content: content,
                summary: "Prepared an interview reply and prep brief for \(recipient.summaryLabel)."
            )
        }
    }

    private func renderWorkspaceDigest(taskSpec: TaskSpec, project: Project) -> String {
        let workspaceLines = workspaceSnapshotLines(for: project)
        let fileInsights = workspaceInsightBlocks(for: project)
        let scheduleSummary = projectSchedules(project.id)
            .prefix(4)
            .map { "- \(displayTitle(for: $0.name)): \(cadenceSummary(for: $0))" }
            .joined(separator: "\n")

        return """
        # Local Automation Report

        ## Objective
        \(taskSpec.objective)

        ## Project
        \(project.name)

        ## Instructions snapshot
        \(project.instructions.trimmingCharacters(in: .whitespacesAndNewlines))

        ## Workspace snapshot
        \(workspaceLines.isEmpty ? "No workspace folder attached." : workspaceLines.joined(separator: "\n"))

        ## File insights
        \(fileInsights.isEmpty ? "No readable text files were sampled from the workspace." : fileInsights.joined(separator: "\n\n"))

        ## Linked schedules
        \(scheduleSummary.isEmpty ? "No project schedules linked." : scheduleSummary)

        ## Assessment
        This local executor completed a deterministic report for the project context. It is strongest on folder-aware automation, task reporting, and shell-backed checks; connector and browser-heavy tasks still need dedicated bridges.

        ## Recommended follow-up
        1. Add browser and connector execution for authenticated workflows.
        2. Persist richer per-run artifacts and verification checks.
        3. Route coding and document tasks to the live model executor once the OpenAI orchestration layer is wired.
        """
    }

    private func renderArxivResearchReport(
        query: String,
        taskSpec: TaskSpec,
        project: Project
    ) async throws -> String {
        let cleanedQuery = query
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parser = ArxivFeedParser()
        let items = try await fetchArxivItems(query: cleanedQuery, parser: parser)
        let queryTerms = cleanedQuery
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count > 2 }

        var rankedItems = items
            .map { item in
                let haystack = "\(item.title) \(item.summary)".lowercased()
                let score = queryTerms.reduce(into: 0) { partialResult, term in
                    if haystack.contains(term) {
                        partialResult += 1
                    }
                }
                return (item, score)
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 {
                    return lhs.1 > rhs.1
                }
                return lhs.0.published > rhs.0.published
            }
            .map(\.0)

        if rankedItems.isEmpty {
            let broaderQuery = broadenResearchQuery(cleanedQuery)
            if broaderQuery != cleanedQuery {
                rankedItems = try await fetchArxivItems(query: broaderQuery, parser: parser)
            }
        }

        let entries = rankedItems.prefix(5).map { item in
            """
            ### \(item.title)
            - Published: \(item.published)
            - Link: \(item.link)
            - Summary: \(item.summary)
            """
        }
        .joined(separator: "\n\n")

        return """
        # arXiv Research Brief

        ## Objective
        \(taskSpec.objective)

        ## Project
        \(project.name)

        ## Query
        \(cleanedQuery.isEmpty ? "ai agents" : cleanedQuery)

        ## Recent papers
        \(entries.isEmpty ? "No arXiv entries were parsed from the public feed." : entries)

        ## Workflow fit
        This run completed a public-web research step over arXiv without needing browser login. If you want follow-up actions such as downloading PDFs, comparing authors on LinkedIn, or opening browser sessions, the app still needs the browser/computer-use bridge.
        """
    }

    private func fetchArxivItems(query: String, parser: ArxivFeedParser) async throws -> [ArxivItem] {
        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "ai-agents"
        guard let url = URL(string: "https://export.arxiv.org/api/query?search_query=all:\(encodedQuery)&start=0&max_results=20&sortBy=submittedDate&sortOrder=descending") else {
            throw NSError(
                domain: "CodexCowork.LocalExecutor",
                code: 91,
                userInfo: [NSLocalizedDescriptionKey: "Could not construct the arXiv query URL."]
            )
        }

        let (data, _) = try await URLSession.shared.data(from: url)
        return parser.parse(data: data)
    }

    private func workspaceSnapshotLines(for project: Project) -> [String] {
        guard let workspaceURL = resolvedWorkspaceURL(for: project) else {
            return []
        }

        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(
            at: workspaceURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ["- \(workspaceURL.path) (unreadable)"]
        }

        let topEntries = entries
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            .prefix(10)

        var lines = ["- Root: \(workspaceURL.path)"]
        for entry in topEntries {
            let resourceValues = try? entry.resourceValues(forKeys: [.isDirectoryKey])
            let prefix = resourceValues?.isDirectory == true ? "folder" : "file"
            lines.append("- \(prefix): \(entry.lastPathComponent)")
        }
        return lines
    }

    private func workspaceInsightBlocks(for project: Project) -> [String] {
        guard let workspaceURL = resolvedWorkspaceURL(for: project) else {
            return []
        }

        let allowedExtensions = Set(["md", "txt", "swift", "ts", "tsx", "js", "json", "py"])
        guard let enumerator = FileManager.default.enumerator(
            at: workspaceURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var blocks: [String] = []
        while let nextURL = enumerator.nextObject() as? URL, blocks.count < 3 {
            let values = try? nextURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else {
                continue
            }
            guard allowedExtensions.contains(nextURL.pathExtension.lowercased()) else {
                continue
            }
            guard let text = try? String(contentsOf: nextURL, encoding: .utf8) else {
                continue
            }
            let excerpt = text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .prefix(8)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !excerpt.isEmpty else {
                continue
            }
            blocks.append("""
            ### \(nextURL.lastPathComponent)
            \(excerpt)
            """)
        }

        return blocks
    }

    private func resolvedWorkspaceURL(for project: Project) -> URL? {
        let displayPath = selectedWorkspaceBookmark(for: project)?.displayPath ?? project.bookmarks.first?.displayPath
        guard let displayPath else {
            return nil
        }
        let expandedPath = NSString(string: displayPath).expandingTildeInPath
        return URL(fileURLWithPath: expandedPath, isDirectory: true)
    }

    private func runShellCommand(_ command: String, workingDirectory: URL?) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.currentDirectoryURL = workingDirectory

        let standardOutput = Pipe()
        let standardError = Pipe()
        process.standardOutput = standardOutput
        process.standardError = standardError

        try process.run()
        process.waitUntilExit()

        let outputData = standardOutput.fileHandleForReading.readDataToEndOfFile()
        let errorData = standardError.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: outputData, encoding: .utf8) ?? ""
        let errorOutput = String(data: errorData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "CodexCowork.LocalExecutor",
                code: Int(process.terminationStatus),
                userInfo: [
                    NSLocalizedDescriptionKey: errorOutput.isEmpty ? "Shell command failed." : errorOutput,
                ]
            )
        }

        return errorOutput.isEmpty ? output : "\(output)\n\(errorOutput)"
    }

    private func executionPlanMessages(for taskSpec: TaskSpec, project: Project) -> [String] {
        let recipe = executionRecipe(for: taskSpec)
        let workspaceLabel = resolvedWorkspaceURL(for: project)?.lastPathComponent ?? "no attached workspace"

        switch recipe {
        case let .shell(command):
            return [
                "Planning lane: deterministic local shell execution.",
                "Preparing to run `\(command)` inside \(workspaceLabel).",
                "Capturing stdout, stderr, and a markdown execution artifact."
            ]
        case let .arxivResearch(query):
            return [
                "Planning lane: public web research.",
                "Querying arXiv for “\(query)” and collecting the newest relevant papers.",
                "Preparing a research brief and flagging any follow-up that still needs browser automation."
            ]
        case let .communicationDraft(kind):
            return [
                "Planning lane: deterministic communication drafting.",
                communicationPlanningMessage(for: kind),
                "Preparing a ready-to-send draft package plus a verification checklist for the live connector steps that still remain."
            ]
        case .connectorDiagnostic:
            return [
                "Planning lane: browser or connector escalation.",
                "Checking imported MCP servers, browser context, and local workspace availability.",
                "Preparing an execution diagnosis because this workflow still needs live connector/browser control."
            ]
        case .workspaceDigest:
            return [
                "Planning lane: deterministic local workspace review.",
                "Inspecting project instructions, folders, and sampled file contents in \(workspaceLabel).",
                "Preparing a local automation report with context, schedules, and next implementation steps."
            ]
        }
    }

    private func researchQuery(from objective: String) -> String {
        let trimmed = objective.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()

        if let aboutRange = lowercased.range(of: "about ") {
            let suffix = String(trimmed[aboutRange.upperBound...])
            let narrowed = suffix
                .components(separatedBy: ",")
                .first ?? suffix
            let stripped = narrowed
                .replacingOccurrences(of: "summarize", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "explain", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "what this app still lacks to match claude cowork", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if stripped.isEmpty == false {
                return stripped
            }
        }

        let cleaned = trimmed
            .replacingOccurrences(of: "find", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "recent", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "latest", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "arxiv", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "papers", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "paper", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "summarize", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "explain", with: "", options: .caseInsensitive)
            .components(separatedBy: ",")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return cleaned.isEmpty ? "ai agents" : cleaned
    }

    private func broadenResearchQuery(_ query: String) -> String {
        let keywords = query
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count > 3 }

        let preferred = keywords.filter { ["browser", "automation", "agent", "agents", "desktop", "tool"].contains($0) }
        let selected = Array((preferred.isEmpty ? keywords : preferred).prefix(3))
        return selected.isEmpty ? "ai agents automation" : selected.joined(separator: " ")
    }

    private func hydratePresentationState() {
        let scheduleConversations = schedules.map(buildScheduleConversation)
        let recoveredClaudeConversations = buildRecoveredClaudeConversations()
        let runConversations = Dictionary(grouping: runs, by: { threadID(for: $0) })
            .compactMap { threadID, groupedRuns in
                buildRunConversation(threadID: threadID, runs: groupedRuns)
            }
        let derivedConversations = scheduleConversations + recoveredClaudeConversations + runConversations

        let manualConversations = conversations.filter { conversation in
            conversation.sourceScheduleID == nil && conversation.sourceRunID == nil
        }

        conversations = (manualConversations + derivedConversations)
            .sorted { lhs, rhs in
                if lhs.lastActivityAt != rhs.lastActivityAt {
                    return lhs.lastActivityAt > rhs.lastActivityAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }

        let dispatchConversationIDs = Set(dispatchConversations().map(\.id))
        if let dispatchSelectedConversationID, dispatchConversationIDs.contains(dispatchSelectedConversationID) == false {
            self.dispatchSelectedConversationID = dispatchConversations().first?.id
        } else if self.dispatchSelectedConversationID == nil {
            self.dispatchSelectedConversationID = dispatchConversations().first?.id
        }

        if activeProjectID == nil {
            activeProjectID = pinnedProjects.first?.id ?? projects.first?.id
        }

        switch activePage {
        case let .project(projectID):
            if projects.contains(where: { $0.id == projectID }) == false {
                activePage = .projects
            }
        case let .scheduledTask(scheduleID):
            if schedules.contains(where: { $0.id == scheduleID }) == false {
                activePage = .scheduled
            }
        case let .conversation(conversationID):
            if conversations.contains(where: { $0.id == conversationID }) == false {
                activeConversationID = nil
                activePage = activeProjectID.map(WorkspacePage.project) ?? .projects
            }
        case .newTask:
            if projects.isEmpty {
                activePage = .projects
            }
        default:
            break
        }
    }

    private func loadClaudeRecoveredArchive() async -> ClaudeRecoveredConversationArchive {
        let projects = self.projects
        let schedules = self.schedules

        return await Task.detached(priority: .utility) {
            let parser = ClaudeLocalStorageTranscriptParser()
            return (try? parser.collect(projects: projects, scheduledTasks: schedules)) ?? .empty
        }.value
    }

    private func buildScheduleConversation(_ schedule: ScheduledTask) -> ConversationThread {
        let relatedRuns = scheduleRuns(schedule.id)
        let latestRun = relatedRuns.first
        let runStatusLines = relatedRuns.prefix(3).map { run in
            "\(run.updatedAt.formatted(date: .abbreviated, time: .shortened)) · \(runStateLabel(run.state))"
        }
        let recoveredMessages = claudeRecoveredArchive.scheduleMessages[schedule.id] ?? []

        var messages: [ConversationMessage] = [
            ConversationMessage(
                role: .user,
                text: schedule.taskSpec.objective,
                timestamp: schedule.createdAt
            ),
            ConversationMessage(
                role: .assistant,
                text: schedule.sourceDescription ?? "This scheduled task runs as its own Cowork session and keeps a per-run history.",
                timestamp: schedule.updatedAt
            ),
            ConversationMessage(
                role: .system,
                text: scheduleConfigurationMessage(schedule, projectName: projectName(for: schedule.taskSpec.projectID)),
                timestamp: schedule.updatedAt
            ),
        ]

        if let importNotes = schedule.importNotes, !importNotes.isEmpty {
            messages.append(
                ConversationMessage(
                    role: .system,
                    text: importNotes,
                    timestamp: schedule.updatedAt
                )
            )
        }

        if recoveredMessages.isEmpty == false {
            messages.append(
                ConversationMessage(
                    role: .system,
                    text: "Recovered Claude Cowork transcript fragments from local IndexedDB/session storage.",
                    timestamp: recoveredMessages.first?.timestamp ?? schedule.updatedAt
                )
            )
            messages.append(contentsOf: recoveredMessages.map(recoveredConversationMessage))
        }

        if !runStatusLines.isEmpty {
            messages.append(
                ConversationMessage(
                    role: .system,
                    text: "Recent runs:\n" + runStatusLines.map { "- \($0)" }.joined(separator: "\n"),
                    timestamp: latestRun?.updatedAt ?? schedule.updatedAt
                )
            )
        }

        return ConversationThread(
            id: StableIdentifier.uuid(for: "desktop-schedule-thread:\(schedule.id.uuidString)"),
            projectID: schedule.taskSpec.projectID,
            title: displayTitle(for: schedule.name),
            summary: latestRun?.summary
                ?? recoveredMessages.last?.text
                ?? (schedule.sourceDescription ?? schedule.taskSpec.objective),
            isRecoveredImport: false,
            sourceScheduleID: schedule.id,
            sourceRunID: nil,
            runIDs: relatedRuns.map(\.id),
            linkedProcessID: nil,
            runCount: relatedRuns.count,
            lastActivityAt: maxDate(
                schedule.updatedAt,
                maxDate(latestRun?.updatedAt ?? schedule.updatedAt, recoveredMessages.last?.timestamp)
            ),
            messages: messages.sorted { $0.timestamp < $1.timestamp }
        )
    }

    private func buildRunConversation(threadID: UUID, runs groupedRuns: [TaskRun]) -> ConversationThread? {
        let sortedRuns = groupedRuns.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        guard
            let latestRun = sortedRuns.max(by: { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt < rhs.updatedAt
                }
                return lhs.createdAt < rhs.createdAt
            }),
            let latestTaskSpec = taskSpecs.first(where: { $0.id == latestRun.taskSpecID })
        else {
            return nil
        }

        let runIDs = Set(sortedRuns.map(\.id))
        let sortedEvents = events
            .filter { event in
                if let runID = event.runID {
                    return runIDs.contains(runID)
                }
                return false
            }
            .sorted { $0.timestamp < $1.timestamp }
        let sortedArtifacts = artifacts
            .filter { runIDs.contains($0.runID) }
            .sorted { $0.updatedAt < $1.updatedAt }

        var messages: [ConversationMessage] = []
        for run in sortedRuns {
            guard let taskSpec = taskSpecs.first(where: { $0.id == run.taskSpecID }) else {
                continue
            }

            messages.append(
                ConversationMessage(
                    role: .user,
                    text: taskSpec.objective,
                    timestamp: run.createdAt
                )
            )
            messages.append(
                ConversationMessage(
                    role: .assistant,
                    text: executionPreviewMessage(for: taskSpec, run: run),
                    timestamp: run.createdAt.addingTimeInterval(1)
                )
            )

            if let schedule = schedules.first(where: { $0.id == run.scheduledTaskID }) {
                messages.append(
                    ConversationMessage(
                        role: .system,
                        text: "Triggered by scheduled task “\(displayTitle(for: schedule.name))”.",
                        timestamp: run.createdAt
                    )
                )
            }

            messages.append(contentsOf: sortedEvents
                .filter { $0.runID == run.id }
                .map(eventConversationMessage)
            )

            for artifact in sortedArtifacts where artifact.runID == run.id {
                messages.append(
                    ConversationMessage(
                        role: .assistant,
                        text: artifactTranscript(for: artifact),
                        timestamp: artifact.updatedAt
                    )
                )
            }

            if let failureSummary = run.failureSummary, !failureSummary.isEmpty {
                messages.append(
                    ConversationMessage(
                        role: .assistant,
                        text: failureSummary,
                        timestamp: run.updatedAt
                    )
                )
            }
        }

        let activeRun = sortedRuns.first(where: { isRunInFlight($0.state) })
        let representativeRun = activeRun ?? latestRun
        let summarySource = sortedArtifacts.last.map(artifactSummaryLine) ?? latestRun.failureSummary ?? latestRun.summary
        let conversationTitle = representativeRun.scheduledTaskID
            .flatMap { scheduleID in schedules.first(where: { $0.id == scheduleID })?.name }
            .map(displayTitle(for:))
            ?? processTitle(for: (sortedRuns.first.flatMap { run in
                taskSpecs.first(where: { $0.id == run.taskSpecID })?.objective
            }) ?? latestTaskSpec.objective)

        return ConversationThread(
            id: threadID,
            projectID: latestTaskSpec.projectID,
            title: conversationTitle,
            summary: summarySource,
            isRecoveredImport: false,
            sourceScheduleID: representativeRun.scheduledTaskID,
            sourceRunID: representativeRun.id,
            runIDs: sortedRuns.map(\.id),
            linkedProcessID: StableIdentifier.uuid(for: "desktop-run-process:\(representativeRun.id.uuidString)"),
            runCount: sortedRuns.count,
            lastActivityAt: representativeRun.updatedAt,
            messages: messages.sorted { $0.timestamp < $1.timestamp }
        )
    }

    private func buildRecoveredClaudeConversations() -> [ConversationThread] {
        schedules.compactMap { schedule in
            claudeRecoveredArchive.scheduleSessions[schedule.id].map { sessions in
                sessions.map { buildRecoveredClaudeConversation(session: $0, schedule: schedule) }
            }
        }
        .flatMap { $0 }
    }

    private func buildRecoveredClaudeConversation(
        session: ClaudeRecoveredSession,
        schedule: ScheduledTask
    ) -> ConversationThread {
        ConversationThread(
            id: StableIdentifier.uuid(for: "desktop-recovered-claude-session:\(session.sessionID)"),
            projectID: schedule.taskSpec.projectID,
            title: session.title,
            summary: session.summary,
            isRecoveredImport: true,
            sourceScheduleID: schedule.id,
            sourceRunID: nil,
            runIDs: [],
            linkedProcessID: nil,
            runCount: 1,
            lastActivityAt: session.lastActivityAt,
            messages: session.messages.map(recoveredConversationMessage)
        )
    }

    private func scheduleConfigurationMessage(_ schedule: ScheduledTask, projectName: String) -> String {
        let nextRun = schedule.nextFireAt?.formatted(date: .abbreviated, time: .shortened) ?? "Not scheduled"
        return """
        Project: \(projectName)
        Cadence: \(cadenceSummary(for: schedule))
        Next run: \(nextRun)
        Power policy: \(schedule.powerPolicy.rawValue.replacingOccurrences(of: "_", with: " "))
        """
    }

    private func executionPreviewMessage(for taskSpec: TaskSpec, run: TaskRun) -> String {
        switch executionRecipe(for: taskSpec) {
        case let .shell(command):
            return "I’ll run `\(command)` inside the selected workspace and capture the output as an artifact."
        case let .arxivResearch(query):
            return "I’ll research recent arXiv results for “\(query)” and turn the public feed into a concise brief."
        case let .communicationDraft(kind):
            switch kind {
            case .replyDraft:
                return "I’ll prepare a reply draft with recipient, subject line, and a verification checklist instead of pretending the email was already sent."
            case .followUp:
                return "I’ll prepare a concrete follow-up draft package, including a ready-to-send message and the checks still required before any live send."
            case .outreachBatch:
                return "I’ll prepare concrete outreach drafts for the imported workflow so the run produces verifiable email content instead of a placeholder diagnosis."
            case .interviewPrep:
                return "I’ll prepare both the recruiter reply draft and an interview prep brief so this run yields a useful package even without live Gmail or browser automation."
            }
        case .connectorDiagnostic:
            return "This task looks browser- or connector-dependent, so I’ll first document the required automation path and current local limitations."
        case .workspaceDigest:
            return "I’ll inspect the project instructions, workspace context, and linked schedules, then produce a local automation report."
        }
    }

    private func eventConversationMessage(_ event: AgentEvent) -> ConversationMessage {
        ConversationMessage(
            role: .system,
            text: event.message,
            timestamp: event.timestamp
        )
    }

    private func recoveredConversationMessage(_ message: ClaudeRecoveredMessage) -> ConversationMessage {
        let role: ConversationRole
        switch message.role {
        case .user:
            role = .user
        case .assistant:
            role = .assistant
        case .system:
            role = .system
        }

        return ConversationMessage(
            role: role,
            text: message.text,
            timestamp: message.timestamp
        )
    }

    private func artifactTranscript(for artifact: ArtifactRecord) -> String {
        let preview = artifactPreviewText(for: artifact.fileURL)
        if preview.isEmpty {
            return "Created artifact \(artifact.title)."
        }
        return """
        Created artifact \(artifact.title).

        \(preview)
        """
    }

    private func artifactSummaryLine(_ artifact: ArtifactRecord) -> String {
        "Artifact: \(artifact.title)"
    }

    private func syncBackgroundProcessesFromRuns() {
        backgroundProcesses = runs.map { run in
            let taskSpec = taskSpecs.first { $0.id == run.taskSpecID }
            let detail = run.failureSummary ?? taskSpec?.objective ?? run.summary

            return BackgroundProcessRecord(
                id: StableIdentifier.uuid(for: "desktop-run-process:\(run.id.uuidString)"),
                projectID: taskSpec?.projectID ?? selectedProject?.id ?? UUID(),
                title: processTitle(for: taskSpec?.objective ?? run.summary),
                detail: detail,
                startedAt: run.createdAt,
                updatedAt: run.updatedAt,
                state: backgroundState(for: run.state),
                linkedConversationID: threadID(for: run),
                linkedRunID: run.id
            )
        }
        .sorted(by: processSort)
    }

    private func hydrateArtifacts() {
        let fileManager = FileManager.default
        guard let rootURL = try? applicationSupportRoot() else {
            artifacts = []
            return
        }

        let artifactsRoot = rootURL.appendingPathComponent("Artifacts", isDirectory: true)
        var hydratedArtifacts: [ArtifactRecord] = []

        for run in runs {
            guard let taskSpec = taskSpecs.first(where: { $0.id == run.taskSpecID }) else {
                continue
            }

            let runDirectory = artifactsRoot.appendingPathComponent(run.id.uuidString, isDirectory: true)
            guard
                fileManager.fileExists(atPath: runDirectory.path),
                let entries = try? fileManager.contentsOfDirectory(
                    at: runDirectory,
                    includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
            else {
                continue
            }

            for entry in entries {
                let values = try? entry.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
                guard values?.isDirectory != true else {
                    continue
                }

                hydratedArtifacts.append(
                    ArtifactRecord(
                        id: StableIdentifier.uuid(for: "artifact:\(run.id.uuidString):\(entry.path)"),
                        runID: run.id,
                        projectID: taskSpec.projectID,
                        title: entry.lastPathComponent,
                        subtitle: processTitle(for: taskSpec.objective),
                        fileURL: entry,
                        updatedAt: values?.contentModificationDate ?? run.updatedAt
                    )
                )
            }
        }

        artifacts = hydratedArtifacts.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func backgroundState(for runState: RunState) -> BackgroundProcessState {
        switch runState {
        case .queued:
            return .queued
        case .planning, .awaitingApproval, .running, .blocked:
            return .running
        case .succeeded:
            return .completed
        case .failed, .canceled:
            return .failed
        }
    }

    private func processSort(lhs: BackgroundProcessRecord, rhs: BackgroundProcessRecord) -> Bool {
        let priority: [BackgroundProcessState: Int] = [
            .running: 0,
            .queued: 1,
            .failed: 2,
            .completed: 3,
        ]
        let lhsPriority = priority[lhs.state, default: 9]
        let rhsPriority = priority[rhs.state, default: 9]

        if lhsPriority != rhsPriority {
            return lhsPriority < rhsPriority
        }
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt
        }
        return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
    }

    private func threadID(for run: TaskRun) -> UUID {
        run.threadID ?? StableIdentifier.uuid(for: "desktop-run-thread:\(run.id.uuidString)")
    }

    private func runsForConversation(_ conversation: ConversationThread) -> [TaskRun] {
        let runIDs = Set(conversation.runIDs + (conversation.sourceRunID.map { [$0] } ?? []))
        guard runIDs.isEmpty == false else {
            return []
        }

        return runs
            .filter { runIDs.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.createdAt > rhs.createdAt
            }
    }

    private func summaryMessage(for summary: ClaudeCoworkImportSummary) -> String {
        var message = "Imported \(summary.projectsImported) projects, \(summary.schedulesImported) schedules, \(summary.extensionsImported) extensions, and \(summary.permissionsImported) permission grants from Claude."
        if !summary.warnings.isEmpty {
            message += " \(summary.warnings.count) warnings need review."
        }
        return message
    }

    private func applicationSupportRoot() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)

        let directory = baseURL.appendingPathComponent("CodexCowork", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory
    }

    private func codexExecutionPrompt(for taskSpec: TaskSpec, project: Project, run: TaskRun) -> String {
        let workspaceLines = workspaceSnapshotLines(for: project)
        let bookmarkLines = project.bookmarks.map { "- \($0.displayPath)" }.joined(separator: "\n")
        let scheduleContext = run.scheduledTaskID.flatMap { scheduleID in
            schedules.first(where: { $0.id == scheduleID })
        }

        var sections: [String] = []
        let generalInstructions = appConfiguration.generalSystemInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if generalInstructions.isEmpty == false {
            sections.append("""
            General system instructions:
            \(generalInstructions)
            """)
        }

        sections.append("""
        Project instructions:
        \(project.instructions.trimmingCharacters(in: .whitespacesAndNewlines))
        """)

        if let taskInstructions = trimmedInstructionText(taskSpec.systemInstructions) {
            sections.append("""
            Task-specific system instructions:
            \(taskInstructions)
            """)
        }

        sections.append("""
        Objective:
        \(taskSpec.objective)
        """)

        sections.append("""
        Output contract:
        \(taskSpec.outputContract)
        """)

        if bookmarkLines.isEmpty == false {
            sections.append("""
            Available workspace folders:
            \(bookmarkLines)
            """)
        }

        if workspaceLines.isEmpty == false {
            sections.append("""
            Workspace snapshot:
            \(workspaceLines.joined(separator: "\n"))
            """)
        }

        if let scheduleContext {
            sections.append("""
            Scheduled task context:
            - Name: \(scheduleContext.name)
            - Cadence: \(cadenceSummary(for: scheduleContext))
            - Source description: \(scheduleContext.sourceDescription ?? scheduleContext.taskSpec.objective)
            """)
        }

        sections.append("""
        Completion rules:
        - Use the configured Codex runtime and installed MCP servers when they are actually relevant.
        - Do not claim any external side effect succeeded unless you can verify it.
        - If a connector or auth boundary blocks completion, say exactly what blocked it and what remains.
        - Return a concise final answer that the app can attach to this run record.
        """)

        return sections.joined(separator: "\n\n")
    }
}

private func displayTitle(for text: String) -> String {
    let sanitized = text.replacingOccurrences(of: "_", with: " ")
    if sanitized.contains("-") {
        return sanitized
            .split(separator: "-")
            .map { $0.capitalized }
            .joined(separator: " ")
    }
    return sanitized.capitalized
}

private func maxDate(_ lhs: Date, _ rhs: Date?) -> Date {
    guard let rhs else {
        return lhs
    }
    return max(lhs, rhs)
}

private func processTitle(for prompt: String) -> String {
    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return "Background Process"
    }

    let pieces = trimmed
        .components(separatedBy: .punctuationCharacters.union(.newlines))
        .flatMap { $0.components(separatedBy: .whitespaces) }
        .filter { !$0.isEmpty }
        .prefix(4)
    let title = pieces.joined(separator: " ")
    return title.isEmpty ? "Background Process" : title.capitalized
}

private struct LocalExecutionResult {
    var summary: String
    var artifactURL: URL
    var recipe: String
}

private struct RenderedLocalArtifact {
    var content: String
    var summary: String
}

private enum CommunicationDraftKind {
    case replyDraft
    case followUp
    case outreachBatch
    case interviewPrep
}

private enum LocalExecutionRecipe {
    case shell(command: String)
    case arxivResearch(query: String)
    case communicationDraft(kind: CommunicationDraftKind)
    case connectorDiagnostic
    case workspaceDigest

    var label: String {
        switch self {
        case .shell:
            return "shell"
        case .arxivResearch:
            return "arxiv_research"
        case let .communicationDraft(kind):
            switch kind {
            case .replyDraft:
                return "communication_reply_draft"
            case .followUp:
                return "communication_follow_up"
            case .outreachBatch:
                return "communication_outreach_batch"
            case .interviewPrep:
                return "communication_interview_prep"
            }
        case .connectorDiagnostic:
            return "connector_diagnostic"
        case .workspaceDigest:
            return "workspace_digest"
        }
    }
}

private struct CommunicationRecipient {
    var name: String
    var salutationName: String
    var email: String?
    var organization: String

    var displayLine: String {
        if let email {
            return "\(name) <\(email)>"
        }
        return "\(name) (live recipient lookup still required)"
    }

    var summaryLabel: String {
        email ?? name
    }
}

private func communicationSourceText(for taskSpec: TaskSpec) -> String {
    communicationFullText(for: taskSpec).lowercased()
}

private func communicationFullText(for taskSpec: TaskSpec) -> String {
    [taskSpec.objective, taskSpec.outputContract]
        .joined(separator: "\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func inferredRecipient(for taskSpec: TaskSpec, kind: CommunicationDraftKind) -> CommunicationRecipient {
    let source = communicationSourceText(for: taskSpec)
    if source.contains("shubha pant") || source.contains("shubpant@cisco.com") {
        return CommunicationRecipient(
            name: "Shubha Pant",
            salutationName: "Shubha",
            email: "shubpant@cisco.com",
            organization: "Cisco Outshift"
        )
    }
    if source.contains("vipin chaudhary") {
        return CommunicationRecipient(
            name: "Professor Vipin Chaudhary",
            salutationName: "Professor Chaudhary",
            email: nil,
            organization: "Case Western Reserve University"
        )
    }
    if source.contains("cleveland clinic") || source.contains("@ccf.org") || source.contains("@clevelandclinic.org") {
        let email = kind == .outreachBatch ? "live-recipient@clevelandclinic.org" : nil
        return CommunicationRecipient(
            name: "Cleveland Clinic Research Contact",
            salutationName: "there",
            email: email,
            organization: "Cleveland Clinic"
        )
    }
    return CommunicationRecipient(
        name: "Target Contact",
        salutationName: "there",
        email: nil,
        organization: inferredOrganization(for: taskSpec)
    )
}

private func inferredSender(for taskSpec: TaskSpec) -> String {
    let source = communicationSourceText(for: taskSpec)
    if source.contains("axg1395@case.edu") || source.contains("school account") || source.contains("school gmail") {
        return "Atharva Gupta <axg1395@case.edu> (school Gmail)"
    }
    if source.contains("atharva.jgupta@gmail.com") || source.contains("account: \"personal\"") || source.contains("personal account") {
        return "Atharva Gupta <atharva.jgupta@gmail.com> (personal Gmail)"
    }
    return "Atharva Gupta (account still needs live selection)"
}

private func inferredSubject(for taskSpec: TaskSpec, kind: CommunicationDraftKind) -> String {
    let fullText = communicationFullText(for: taskSpec)
    let source = fullText.lowercased()
    let quotedSubject = extractQuotedValue(in: fullText, after: "subject is \"")
        ?? extractQuotedValue(in: fullText, after: "subject: \"")

    switch kind {
    case .replyDraft:
        if let quotedSubject {
            return quotedSubject.hasPrefix("Re:") ? quotedSubject : "Re: \(quotedSubject)"
        }
        if source.contains("cisco outshift") {
            return "Re: Cisco Outshift"
        }
        return "Re: \(inferredOrganization(for: taskSpec))"
    case .followUp:
        if let quotedSubject {
            return quotedSubject.hasPrefix("Re:") ? quotedSubject : "Re: \(quotedSubject)"
        }
        return "Quick follow-up on \(inferredOrganization(for: taskSpec))"
    case .outreachBatch:
        if source.contains("cleveland clinic") {
            return "Cleveland Clinic research alignment"
        }
        return "\(inferredOrganization(for: taskSpec)) collaboration fit"
    case .interviewPrep:
        if source.contains("cisco outshift") {
            return "Re: Cisco Outshift interview details"
        }
        return "Re: Interview details"
    }
}

private func inferredOrganization(for taskSpec: TaskSpec) -> String {
    let source = communicationSourceText(for: taskSpec)
    if source.contains("cisco outshift") {
        return "Cisco Outshift"
    }
    if source.contains("cisco") {
        return "Cisco"
    }
    if source.contains("cleveland clinic") {
        return "Cleveland Clinic"
    }
    if source.contains("vipin chaudhary") {
        return "Professor Vipin Chaudhary's lab"
    }
    if source.contains("outreach") && source.contains("hiring") {
        return "the outreach target"
    }
    return "the opportunity"
}

private func communicationVerificationChecklist(for taskSpec: TaskSpec, kind: CommunicationDraftKind) -> String {
    let source = communicationSourceText(for: taskSpec)

    var lines = [
        "## Verification checklist",
        "- Confirm the live recipient and thread before sending anything.",
        "- Confirm the correct sending account matches the imported workflow.",
    ]

    switch kind {
    case .replyDraft:
        lines.append("- Re-open the live email thread and verify the reply stays on-thread.")
    case .followUp:
        lines.append("- Verify the last outbound note is older than the threshold in the imported schedule.")
        lines.append("- Add one new detail from recent target activity before sending.")
    case .outreachBatch:
        lines.append("- Review the live target list, stop flags, and email count before sending.")
        lines.append("- Personalize each draft to the selected contact instead of sending the template as-is.")
    case .interviewPrep:
        lines.append("- Verify the recruiter email details, proposed times, and any role-specific instructions.")
        lines.append("- Check the next two weeks of calendar availability before replying.")
    }

    if source.contains("supabase") {
        lines.append("- Log the final send or draft state to Supabase once live execution is wired.")
    }
    if source.contains("max 3 emails") {
        lines.append("- Respect the imported hard limit of three emails in a single session.")
    }
    if source.contains("stop_outreach=true") {
        lines.append("- Do not send if the live target record has `stop_outreach=true`.")
    }

    return lines.joined(separator: "\n")
}

private func communicationCueSummary(from sourceText: String) -> String {
    let lines = sourceText
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { line in
            guard line.isEmpty == false else {
                return false
            }
            return line != "```" && line != "---"
        }
        .prefix(6)
        .map { line in
            line.hasPrefix("-") || line.hasPrefix("1.") || line.hasPrefix("2.") || line.hasPrefix("3.") ? line : "- \(line)"
        }

    return lines.isEmpty ? "No additional imported workflow instructions were available." : lines.joined(separator: "\n")
}

private func communicationPlanningMessage(for kind: CommunicationDraftKind) -> String {
    switch kind {
    case .replyDraft:
        return "Extracting the recipient, subject line, and tone from the imported workflow so the run produces a real reply draft."
    case .followUp:
        return "Extracting follow-up timing, tone, and sender constraints so the run produces a ready-to-send follow-up draft."
    case .outreachBatch:
        return "Preparing concrete outreach templates for the imported workflow instead of stopping at a connector diagnosis."
    case .interviewPrep:
        return "Preparing both the recruiter reply and a concise interview prep brief from the imported Cisco workflow."
    }
}

private func extractQuotedValue(in text: String, after marker: String) -> String? {
    guard let range = text.range(of: marker, options: .caseInsensitive) else {
        return nil
    }

    let suffix = text[range.upperBound...]
    guard let endIndex = suffix.firstIndex(of: "\"") else {
        return nil
    }

    let value = suffix[..<endIndex].trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
}

private func safeFileStem(_ value: String) -> String {
    let lowered = value.lowercased()
    let allowed = lowered.map { character -> Character in
        if character.isLetter || character.isNumber {
            return character
        }
        return "-"
    }
    let stem = String(allowed)
        .split(separator: "-", omittingEmptySubsequences: true)
        .joined(separator: "-")
    return stem.isEmpty ? "task-output" : stem
}

private func projectRootURL() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}

private func trimmedInstructionText(_ value: String?) -> String? {
    guard let value else {
        return nil
    }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func normalizedPreferredModelName(_ value: String?) -> String? {
    guard let value = trimmedInstructionText(value) else {
        return nil
    }
    return value == "Codex default" ? nil : value
}

private func cadenceSummary(for task: ScheduledTask) -> String {
    switch task.cadence.kind {
    case .daily:
        return "Daily"
    case .weekly:
        return "Weekly"
    case .monthly:
        return "Monthly"
    case .once:
        return "One-time"
    case .custom:
        return task.cadence.customExpression ?? "Custom"
    }
}

private func runStateLabel(_ state: RunState) -> String {
    switch state {
    case .queued:
        return "Queued"
    case .planning:
        return "Planning"
    case .awaitingApproval:
        return "Awaiting approval"
    case .running:
        return "Running"
    case .blocked:
        return "Blocked"
    case .succeeded:
        return "Completed"
    case .failed:
        return "Failed"
    case .canceled:
        return "Canceled"
    }
}

private func isRunInFlight(_ state: RunState) -> Bool {
    switch state {
    case .queued, .planning, .awaitingApproval, .running, .blocked:
        return true
    case .succeeded, .failed, .canceled:
        return false
    }
}

private func artifactPreviewText(for fileURL: URL, maxLines: Int = 18) -> String {
    guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
        return ""
    }

    let lines = text
        .split(separator: "\n", omittingEmptySubsequences: false)
        .prefix(maxLines)
        .map(String.init)
        .joined(separator: "\n")

    return lines.trimmingCharacters(in: .whitespacesAndNewlines)
}

private struct ArxivItem {
    var title: String
    var summary: String
    var link: String
    var published: String
}

private final class ArxivFeedParser: NSObject, XMLParserDelegate {
    private var items: [ArxivItem] = []
    private var currentElement = ""
    private var currentTitle = ""
    private var currentSummary = ""
    private var currentLink = ""
    private var currentPublished = ""
    private var insideEntry = false

    func parse(data: Data) -> [ArxivItem] {
        items = []
        currentElement = ""
        currentTitle = ""
        currentSummary = ""
        currentLink = ""
        currentPublished = ""
        insideEntry = false

        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "entry" {
            insideEntry = true
            currentTitle = ""
            currentSummary = ""
            currentLink = ""
            currentPublished = ""
        }
        if insideEntry, elementName == "link", currentLink.isEmpty, let href = attributeDict["href"] {
            currentLink = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideEntry else {
            return
        }
        switch currentElement {
        case "title":
            currentTitle += string
        case "summary":
            currentSummary += string
        case "published":
            currentPublished += string
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "entry" {
            insideEntry = false
            items.append(
                ArxivItem(
                    title: normalizeXMLText(currentTitle),
                    summary: normalizeXMLText(currentSummary),
                    link: normalizeXMLText(currentLink),
                    published: normalizeXMLText(currentPublished)
                )
            )
        }
        currentElement = ""
    }

    private func normalizeXMLText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
