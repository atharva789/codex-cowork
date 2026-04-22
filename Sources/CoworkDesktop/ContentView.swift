import CoworkCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @Namespace private var sidebarNavSelectionMotion
    @Namespace private var sidebarScheduleSelectionMotion
    @Namespace private var sidebarProjectSelectionMotion
    @Namespace private var sidebarDispatchSelectionMotion

    private let timestampStyle = Date.FormatStyle(date: .abbreviated, time: .shortened)
    private let relativeStyle = RelativeDateTimeFormatter()

    var body: some View {
        GeometryReader { proxy in
            let scale = CGFloat(model.interfaceScale)

            HStack(spacing: 0) {
                SidebarView(
                    model: model,
                    relativeStyle: relativeStyle,
                    navSelectionMotion: sidebarNavSelectionMotion,
                    scheduleSelectionMotion: sidebarScheduleSelectionMotion,
                    projectSelectionMotion: sidebarProjectSelectionMotion,
                    dispatchSelectionMotion: sidebarDispatchSelectionMotion
                )
                    .frame(width: model.sidebarCollapsed ? 104 : 324)
                    .background(CoworkPalette.sidebar)
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(CoworkPalette.border)
                            .frame(width: 1)
                    }

                animatedPageSurface
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CoworkPalette.canvas)
            }
            .frame(
                width: proxy.size.width / max(scale, 0.01),
                height: proxy.size.height / max(scale, 0.01),
                alignment: .topLeading
            )
            .scaleEffect(scale, anchor: .topLeading)
        }
        .background(CoworkPalette.canvas)
        .preferredColorScheme(.dark)
        .animation(CoworkMotion.sidebar, value: model.sidebarCollapsed)
        .animation(CoworkMotion.zoom, value: model.interfaceScale)
        .sheet(isPresented: $model.quickTaskPresented) {
            QuickTaskSheet(model: model)
        }
        .sheet(isPresented: $model.searchPresented) {
            CommandPaletteSheet(model: model)
        }
        .sheet(isPresented: $model.scheduleComposerPresented) {
            ScheduleComposerSheet(model: model)
        }
        .sheet(isPresented: $model.accountSheetPresented) {
            AccountSheetView(model: model)
        }
        .background(WindowChromeConfigurator())
        .task {
            await model.bootstrapIfNeeded()
        }
    }

    private var animatedPageSurface: some View {
        ZStack {
            pageSurface
                .id(pageIdentity)
                .transition(CoworkMotion.pageTransition)
        }
        .clipped()
        .animation(CoworkMotion.page, value: pageIdentity)
    }

    @ViewBuilder
    private var pageSurface: some View {
        switch model.activePage {
        case .newTask:
            NewTaskPageView(model: model)
        case .projects:
            ProjectsPageView(model: model, relativeStyle: relativeStyle)
        case .scheduled:
            ScheduledPageView(model: model)
        case let .scheduledTask(scheduleID):
            if let task = model.schedules.first(where: { $0.id == scheduleID }) {
                ScheduledTaskDetailPageView(model: model, task: task, timestampStyle: timestampStyle)
            } else {
                EmptyWorkspaceView()
            }
        case let .conversation(conversationID):
            if let conversation = model.conversation(with: conversationID) {
                ConversationDetailPageView(
                    model: model,
                    conversation: conversation,
                    relativeStyle: relativeStyle,
                    timestampStyle: timestampStyle
                )
            } else {
                EmptyWorkspaceView()
            }
        case .dispatch:
            DispatchPageView(model: model, relativeStyle: relativeStyle)
        case .customize:
            CustomizePageView(model: model, timestampStyle: timestampStyle)
        case let .project(projectID):
            if let project = model.projects.first(where: { $0.id == projectID }) {
                ProjectWorkspacePageView(
                    model: model,
                    project: project,
                    relativeStyle: relativeStyle,
                    timestampStyle: timestampStyle
                )
            } else {
                EmptyWorkspaceView()
            }
        }
    }

    private var pageIdentity: String {
        switch model.activePage {
        case .newTask:
            return "new-task"
        case .projects:
            return "projects"
        case .scheduled:
            return "scheduled"
        case let .scheduledTask(scheduleID):
            return "scheduled-task-\(scheduleID.uuidString)"
        case let .conversation(conversationID):
            return "conversation-\(conversationID.uuidString)"
        case .dispatch:
            return "dispatch"
        case .customize:
            return "customize"
        case let .project(projectID):
            return "project-\(projectID.uuidString)"
        }
    }
}

private struct SidebarView: View {
    @ObservedObject var model: AppModel
    let relativeStyle: RelativeDateTimeFormatter
    let navSelectionMotion: Namespace.ID
    let scheduleSelectionMotion: Namespace.ID
    let projectSelectionMotion: Namespace.ID
    let dispatchSelectionMotion: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topControls
            modeTabs
            navigationRows

            Group {
                if model.sidebarCollapsed {
                    compactSidebarBody
                        .transition(CoworkMotion.sidebarBodyTransition)
                } else {
                    expandedSidebarBody
                        .transition(CoworkMotion.sidebarBodyTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .animation(CoworkMotion.sidebar, value: model.sidebarCollapsed)

            sidebarFooter
        }
        .padding(.top, 14)
    }

    private var topControls: some View {
        HStack(spacing: 10) {
            Button {
                model.showProjectsPage()
            } label: {
                CodexMarkView(size: 40)
            }
            .buttonStyle(.plain)

            Button {
                model.toggleSidebar()
            } label: {
                Image(systemName: model.sidebarCollapsed ? "sidebar.right" : "sidebar.left")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(IconChromeButtonStyle())

            Button {
                model.searchPresented = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(IconChromeButtonStyle())

            if !model.sidebarCollapsed {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, model.sidebarCollapsed ? 12 : 16)
        .padding(.bottom, 16)
    }

    private var modeTabs: some View {
        HStack(spacing: 10) {
            modeTab(title: model.sidebarCollapsed ? nil : "Cowork", icon: "checklist")
            if !model.sidebarCollapsed {
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private var expandedSidebarBody: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                sidebarScheduleSection
                sidebarDispatchSection
                pinnedProjectsSection
                recentsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
    }

    private var compactSidebarBody: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                collapsedSections
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
    }

    private var navigationRows: some View {
        VStack(spacing: 4) {
            SidebarNavRow(
                collapsed: model.sidebarCollapsed,
                title: "New task",
                icon: "plus",
                isSelected: model.activePage == .newTask,
                selectionNamespace: navSelectionMotion,
                action: { model.showNewTaskPage() }
            )
            SidebarNavRow(
                collapsed: model.sidebarCollapsed,
                title: "Projects",
                icon: "tray",
                isSelected: model.activePage == .projects,
                selectionNamespace: navSelectionMotion,
                action: { model.showProjectsPage() }
            )
            SidebarNavRow(
                collapsed: model.sidebarCollapsed,
                title: "Scheduled",
                icon: "clock",
                isSelected: isScheduledSelected,
                selectionNamespace: navSelectionMotion,
                action: { model.showScheduledPage() }
            )
            SidebarNavRow(
                collapsed: model.sidebarCollapsed,
                title: "Dispatch",
                icon: "calendar",
                isSelected: model.activePage == .dispatch,
                selectionNamespace: navSelectionMotion,
                action: { model.showDispatchPage() }
            )
            SidebarNavRow(
                collapsed: model.sidebarCollapsed,
                title: "Customize",
                icon: "briefcase",
                isSelected: model.activePage == .customize,
                selectionNamespace: navSelectionMotion,
                action: { model.showCustomizePage() }
            )
        }
        .padding(.horizontal, 12)
        .animation(CoworkMotion.selection, value: model.activePage)
    }

    private var sidebarScheduleSection: some View {
        SidebarSection(
            title: "Scheduled",
            isExpanded: model.isSidebarSectionExpanded(.scheduled),
            toggleAction: { model.toggleSidebarSection(.scheduled) }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.schedules.prefix(12)) { task in
                    Button {
                        model.showScheduledTask(task.id)
                    } label: {
                        HStack(spacing: 11) {
                            if task.enabled {
                                Circle()
                                    .fill(CoworkPalette.dot)
                                    .frame(width: 9, height: 9)
                            } else {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundStyle(CoworkPalette.warning)
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 10, height: 10)
                            }

                            Text(displayTitle(for: task.name))
                                .font(CoworkTypography.sidebarItem)
                                .foregroundStyle(CoworkPalette.text)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(alignment: .leading) {
                            if isScheduleSelected(task.id) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(CoworkPalette.selection)
                                    .matchedGeometryEffect(id: "sidebar-schedule-selection", in: scheduleSelectionMotion)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var sidebarDispatchSection: some View {
        SidebarSection(
            title: "Dispatch",
            isExpanded: model.isSidebarSectionExpanded(.dispatch),
            toggleAction: { model.toggleSidebarSection(.dispatch) }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if model.dispatchProcesses().isEmpty {
                    Text("No dispatched tasks yet.")
                        .font(CoworkTypography.sidebarMeta)
                        .foregroundStyle(CoworkPalette.muted)
                } else {
                    ForEach(model.dispatchProcesses().prefix(6)) { process in
                        Button {
                            model.showDispatchPage()
                        } label: {
                            HStack(spacing: 12) {
                                statusGlyph(for: process.state)
                                Text(process.title)
                                    .font(CoworkTypography.sidebarItem)
                                    .foregroundStyle(CoworkPalette.text)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(alignment: .leading) {
                                if model.activePage == .dispatch {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(CoworkPalette.selection)
                                        .matchedGeometryEffect(id: "sidebar-dispatch-selection", in: dispatchSelectionMotion)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var pinnedProjectsSection: some View {
        SidebarSection(
            title: "Pinned",
            isExpanded: model.isSidebarSectionExpanded(.pinned),
            toggleAction: { model.toggleSidebarSection(.pinned) }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.pinnedProjects.prefix(8)) { project in
                    Button {
                        model.selectProject(project.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "tray")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(CoworkPalette.muted)
                            Text(project.name)
                                .font(CoworkTypography.sidebarItem)
                                .foregroundStyle(CoworkPalette.text)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(alignment: .leading) {
                            if isProjectSelected(project.id) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(CoworkPalette.selection)
                                    .matchedGeometryEffect(id: "sidebar-project-selection", in: projectSelectionMotion)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var recentsSection: some View {
        SidebarSection(
            title: "Recents",
            isExpanded: model.isSidebarSectionExpanded(.recents),
            toggleAction: { model.toggleSidebarSection(.recents) }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if model.recentThreads.isEmpty {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(CoworkPalette.panel)
                        .frame(height: 120)
                } else {
                    ForEach(model.recentThreads.prefix(4)) { conversation in
                        Button {
                            model.openConversation(conversation.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(conversation.title)
                                    .font(CoworkTypography.sidebarItem)
                                    .foregroundStyle(CoworkPalette.text)
                                    .lineLimit(1)
                                Text(relativeStyle.localizedString(for: conversation.lastActivityAt, relativeTo: Date()))
                                    .font(CoworkTypography.sidebarMeta)
                                    .foregroundStyle(CoworkPalette.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(CoworkPalette.panel)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var collapsedSections: some View {
        VStack(spacing: 18) {
            ForEach(model.schedules.prefix(5)) { task in
                Button {
                    model.showScheduledTask(task.id)
                } label: {
                    if task.enabled {
                        Circle()
                            .fill(CoworkPalette.dot)
                            .frame(width: 10, height: 10)
                    } else {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CoworkPalette.warning)
                    }
                }
                .buttonStyle(.plain)
            }

            ForEach(model.pinnedProjects.prefix(4)) { project in
                Button {
                    model.selectProject(project.id)
                } label: {
                    Image(systemName: "tray")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isProjectSelected(project.id) ? CoworkPalette.text : CoworkPalette.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(CoworkPalette.border.opacity(0.7))
                .frame(height: 1)

            Button {
                model.accountSheetPresented = true
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: model.codexAccount.isLoggedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(model.codexAccount.isLoggedIn ? CoworkPalette.text : CoworkPalette.muted)
                        if model.codexAccount.isLoggedIn {
                            Circle()
                                .fill(CoworkPalette.success)
                                .frame(width: 7, height: 7)
                        }
                    }

                    if !model.sidebarCollapsed {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.accountDisplayName)
                                .font(CoworkTypography.sidebarItem)
                                .foregroundStyle(CoworkPalette.text)
                                .lineLimit(1)
                            Text(model.codexAccount.isLoggedIn ? "Powered by Codex" : "Open account controls")
                                .font(CoworkTypography.sidebarMeta)
                                .foregroundStyle(CoworkPalette.muted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CoworkPalette.muted)
                }
                .padding(.horizontal, model.sidebarCollapsed ? 12 : 18)
                .padding(.vertical, 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var isScheduledSelected: Bool {
        switch model.activePage {
        case .scheduled, .scheduledTask:
            return true
        default:
            return false
        }
    }

    private func statusGlyph(for state: BackgroundProcessState) -> some View {
        Group {
            switch state {
            case .running:
                ProgressView()
                    .controlSize(.small)
                    .tint(CoworkPalette.text)
            case .completed:
                Image(systemName: "checkmark")
                    .foregroundStyle(CoworkPalette.success)
            case .failed:
                Image(systemName: "xmark")
                    .foregroundStyle(CoworkPalette.warning)
            case .queued:
                Circle()
                    .fill(CoworkPalette.muted)
                    .frame(width: 9, height: 9)
            }
        }
        .frame(width: 12, height: 12)
    }

    private func modeTab(title: String?, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
            if let title {
                Text(title)
                    .font(CoworkTypography.tab)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .foregroundStyle(CoworkPalette.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: title == nil ? 42 : nil)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(CoworkPalette.selection)
        )
        .animation(CoworkMotion.sidebar, value: model.sidebarCollapsed)
    }

    private func isProjectSelected(_ projectID: UUID) -> Bool {
        if case let .project(activeProjectID) = model.activePage {
            return activeProjectID == projectID
        }
        return false
    }

    private func isScheduleSelected(_ scheduleID: UUID) -> Bool {
        if case let .scheduledTask(activeScheduleID) = model.activePage {
            return activeScheduleID == scheduleID
        }
        return false
    }
}

private struct ProjectsPageView: View {
    @ObservedObject var model: AppModel
    let relativeStyle: RelativeDateTimeFormatter

    private let columns = [
        GridItem(.flexible(minimum: 280), spacing: 18),
        GridItem(.flexible(minimum: 280), spacing: 18),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ClaudePageHeader(
                    title: "Projects",
                    subtitle: nil,
                    trailing: {
                        ChromeActionButton(title: "New project", accent: false) {
                            Task { await model.createProject() }
                        }
                    }
                )

                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(model.pinnedProjects) { project in
                        Button {
                            model.selectProject(project.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(project.name)
                                    .font(CoworkTypography.cardTitle)
                                    .foregroundStyle(CoworkPalette.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if !project.memorySummary.isEmpty {
                                    Text(project.memorySummary)
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.muted)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }

                                Spacer(minLength: 8)

                                Text(relativeStyle.localizedString(for: project.updatedAt, relativeTo: Date()))
                                    .font(CoworkTypography.cardMeta)
                                    .foregroundStyle(CoworkPalette.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(22)
                            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
                            .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(CoworkPalette.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
    }
}

private struct ScheduledPageView: View {
    @ObservedObject var model: AppModel

    private let columns = [
        GridItem(.flexible(minimum: 320), spacing: 22),
        GridItem(.flexible(minimum: 320), spacing: 22),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ClaudePageHeader(
                    title: "Scheduled tasks",
                    subtitle: "Run tasks on a cadence and inspect each workflow’s local queue and history.",
                    trailing: {
                        ChromeActionButton(title: "New task", accent: false) {
                            model.showScheduleComposer()
                        }
                    }
                )

                HStack(spacing: 18) {
                    HStack(spacing: 14) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 20))
                            .foregroundStyle(CoworkPalette.muted)
                        Text("The current run loop polls locally while this desktop app is open. Wake and lid-closed helper execution still need the background agent.")
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.text)
                        Spacer()
                    }

                    HStack(spacing: 14) {
                        Image(systemName: "sun.max")
                            .foregroundStyle(CoworkPalette.muted)
                        Text("Keep awake")
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.text)
                        Toggle("", isOn: $model.keepAwakeEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
                .padding(20)
                .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(CoworkPalette.border, lineWidth: 1)
                )

                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(model.schedules) { task in
                        Button {
                            model.showScheduledTask(task.id)
                        } label: {
                            ScheduledTaskCard(task: task)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
    }
}

private struct QuickTaskSheet: View {
    @ObservedObject var model: AppModel
    @FocusState private var quickTaskFocused: Bool
    @State private var activeSelector: InlineSelectorKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New task")
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)

            Text("Queue a task without leaving the current workspace.")
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.muted)

            TextEditor(text: $model.quickTaskText)
                .scrollContentBackground(.hidden)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .padding(12)
                .frame(height: 124)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(CoworkPalette.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(CoworkPalette.border, lineWidth: 1)
                )
                .focused($quickTaskFocused)

            VStack(alignment: .leading, spacing: 8) {
                Text("Task-specific instructions")
                    .font(CoworkTypography.cardMeta.weight(.semibold))
                    .foregroundStyle(CoworkPalette.muted)
                TextEditor(text: $model.quickTaskSystemInstructions)
                    .scrollContentBackground(.hidden)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.text)
                    .padding(12)
                    .frame(height: 92)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(CoworkPalette.panelRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(CoworkPalette.border, lineWidth: 1)
                    )
            }

            HStack(spacing: 12) {
                selectorButton(
                    kind: .project,
                    icon: "tray",
                    text: selectedProjectLabel
                )
                selectorButton(
                    kind: .mode,
                    icon: "sparkles",
                    text: model.composerMode.rawValue
                )
                selectorButton(
                    kind: .model,
                    icon: "cpu",
                    text: model.selectedModelName
                )
            }

            if let activeSelector {
                inlineSelector(for: activeSelector)
            }

            HStack {
                Spacer()

                ChromeActionButton(title: "Cancel", accent: false) {
                    model.quickTaskPresented = false
                }

                ChromeActionButton(title: "Queue task", accent: true) {
                    Task { await model.launchQuickTask() }
                }
            }
        }
        .padding(24)
        .frame(width: 620)
        .background(CoworkPalette.canvas)
        .preferredColorScheme(.dark)
        .onAppear {
            quickTaskFocused = true
        }
    }

    private var selectedProjectLabel: String {
        if let projectID = model.quickTaskProjectID ?? model.selectedProject?.id {
            return model.projectName(for: projectID)
        }
        return "Choose project"
    }

    private func selectorButton(kind: InlineSelectorKind, icon: String, text: String) -> some View {
        ControlChipButton(
            icon: icon,
            text: text,
            isActive: activeSelector == kind
        ) {
            toggleSelector(kind)
        }
    }

    @ViewBuilder
    private func inlineSelector(for kind: InlineSelectorKind) -> some View {
        switch kind {
        case .project:
            InlineSelectorPanel(
                title: "Project",
                options: model.pinnedProjects.map {
                    SelectorOption(id: $0.id.uuidString, title: $0.name)
                },
                selectedID: (model.quickTaskProjectID ?? model.selectedProject?.id)?.uuidString
            ) { option in
                if let projectID = UUID(uuidString: option.id) {
                    model.quickTaskProjectID = projectID
                }
                activeSelector = nil
            }
        case .mode:
            InlineSelectorPanel(
                title: "Mode",
                options: ComposerMode.allCases.map {
                    SelectorOption(
                        id: $0.id,
                        title: $0.rawValue,
                        subtitle: modeDescription($0)
                    )
                },
                selectedID: model.composerMode.id
            ) { option in
                if let mode = ComposerMode.allCases.first(where: { $0.id == option.id }) {
                    model.composerMode = mode
                }
                activeSelector = nil
            }
        case .model:
            InlineSelectorPanel(
                title: "Model",
                options: model.availableModels.map {
                    SelectorOption(
                        id: $0,
                        title: $0,
                        subtitle: modelSubtitle(for: $0)
                    )
                },
                selectedID: model.selectedModelName
            ) { option in
                model.selectedModelName = option.id
                activeSelector = nil
            }
        case .workspace:
            EmptyView()
        }
    }

    private func toggleSelector(_ kind: InlineSelectorKind) {
        activeSelector = activeSelector == kind ? nil : kind
    }

    private func modeDescription(_ mode: ComposerMode) -> String {
        switch mode {
        case .ask:
            return "Research, summarization, and general knowledge work."
        case .agent:
            return "Longer-running automation with more autonomy."
        case .edit:
            return "Bias toward local file and code changes."
        }
    }

    private func modelSubtitle(for name: String) -> String {
        switch name {
        case "Codex default":
            return "Use the model configured in the signed-in Codex account."
        case "GPT-5.4-mini":
            return "Lower-latency automation and lighter task runs."
        default:
            return "Higher-capability planning, orchestration, and mixed workflows."
        }
    }
}

private struct NewTaskPageView: View {
    @ObservedObject var model: AppModel
    @FocusState private var composerFocused: Bool
    @State private var activeSelector: InlineSelectorKind?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ClaudePageHeader(
                    title: "New task",
                    subtitle: "Start a task first, then route it into a project, Dispatch, or a schedule. This matches Cowork’s core flow more closely than launching from a static dashboard.",
                    trailing: {
                        HStack(spacing: 12) {
                            ChromeActionButton(title: "Quick task", accent: false) {
                                model.beginNewTask()
                            }
                            ChromeActionButton(title: "Schedule", accent: false) {
                                model.showScheduleComposer(for: model.newTaskProjectID)
                            }
                        }
                    }
                )

                VStack(alignment: .leading, spacing: 18) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(CoworkPalette.panel)

                        if model.newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Describe the outcome you want, the sources or apps it may need, and how you want the result delivered.")
                                .font(CoworkTypography.composerPlaceholder)
                                .foregroundStyle(CoworkPalette.muted)
                                .padding(.horizontal, 24)
                                .padding(.top, 22)
                        }

                        TextEditor(text: $model.newTaskText)
                            .scrollContentBackground(.hidden)
                            .font(CoworkTypography.composer)
                            .foregroundStyle(CoworkPalette.text)
                            .padding(.horizontal, 20)
                            .padding(.top, 18)
                            .padding(.bottom, 78)
                            .background(Color.clear)
                            .focused($composerFocused)

                        VStack(spacing: 0) {
                            Spacer()

                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Dispatch-compatible")
                                        .font(CoworkTypography.cardMeta.weight(.semibold))
                                        .foregroundStyle(CoworkPalette.muted)
                                    Text("The task stays trackable in Dispatch while the project thread keeps its place.")
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.muted)
                                }

                                Spacer()

                                Button {
                                    Task { await model.launchNewTaskPageTask() }
                                } label: {
                                    HStack(spacing: 10) {
                                        Text("Start task")
                                            .font(CoworkTypography.action)
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 15, weight: .bold))
                                    }
                                    .foregroundStyle(model.newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CoworkPalette.muted : CoworkPalette.canvas)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(model.newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CoworkPalette.selection : CoworkPalette.accent)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(model.newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            .padding(.horizontal, 22)
                            .padding(.bottom, 18)
                        }
                    }
                    .frame(minHeight: 260)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(CoworkPalette.border, lineWidth: 1)
                    )

                    HStack(spacing: 14) {
                        selectorButton(kind: .project, icon: "tray", text: selectedProjectLabel)
                        selectorButton(kind: .mode, icon: "sparkles", text: model.composerMode.rawValue)
                        Spacer()
                        selectorButton(kind: .model, icon: "cpu", text: model.selectedModelName)
                    }

                    if let activeSelector {
                        inlineSelector(for: activeSelector)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Task-specific instructions")
                            .font(CoworkTypography.cardMeta.weight(.semibold))
                            .foregroundStyle(CoworkPalette.muted)
                        TextEditor(text: $model.newTaskSystemInstructions)
                            .scrollContentBackground(.hidden)
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.text)
                            .padding(12)
                            .frame(minHeight: 110)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(CoworkPalette.panelRaised)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(CoworkPalette.border, lineWidth: 1)
                            )
                    }
                }

                HStack(alignment: .top, spacing: 18) {
                    PanelCard(title: "How this should feel") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("1. Start from a task, not a dashboard.")
                            Text("2. Keep the live thread readable while work runs in Dispatch.")
                            Text("3. Route into a project once the task has context and artifacts.")
                        }
                        .font(CoworkTypography.cardBody)
                        .foregroundStyle(CoworkPalette.muted)
                    }

                    PanelCard(title: "Recent threads") {
                        if model.recentThreads.isEmpty {
                            Text("No recent task threads yet.")
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.muted)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(model.recentThreads.prefix(4)) { conversation in
                                    Button {
                                        model.openConversation(conversation.id)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(conversation.title)
                                                .font(CoworkTypography.cardBody)
                                                .foregroundStyle(CoworkPalette.text)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Text(conversation.summary)
                                                .font(CoworkTypography.cardMeta)
                                                .foregroundStyle(CoworkPalette.muted)
                                                .lineLimit(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .padding(12)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(CoworkPalette.panelRaised)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .onAppear {
            composerFocused = true
        }
    }

    private var selectedProjectLabel: String {
        if let projectID = model.newTaskProjectID {
            return model.projectName(for: projectID)
        }
        return "Choose project"
    }

    private func selectorButton(kind: InlineSelectorKind, icon: String, text: String) -> some View {
        ControlChipButton(icon: icon, text: text, isActive: activeSelector == kind) {
            activeSelector = activeSelector == kind ? nil : kind
        }
    }

    @ViewBuilder
    private func inlineSelector(for kind: InlineSelectorKind) -> some View {
        switch kind {
        case .project:
            InlineSelectorPanel(
                title: "Project",
                options: model.pinnedProjects.map { SelectorOption(id: $0.id.uuidString, title: $0.name) },
                selectedID: model.newTaskProjectID?.uuidString
            ) { option in
                if let projectID = UUID(uuidString: option.id) {
                    model.newTaskProjectID = projectID
                }
                activeSelector = nil
            }
        case .mode:
            InlineSelectorPanel(
                title: "Mode",
                options: ComposerMode.allCases.map {
                    SelectorOption(id: $0.id, title: $0.rawValue, subtitle: newTaskModeDescription($0))
                },
                selectedID: model.composerMode.id
            ) { option in
                if let mode = ComposerMode.allCases.first(where: { $0.id == option.id }) {
                    model.composerMode = mode
                }
                activeSelector = nil
            }
        case .model:
            InlineSelectorPanel(
                title: "Model",
                options: model.availableModels.map {
                    SelectorOption(id: $0, title: $0, subtitle: modelSubtitle(for: $0))
                },
                selectedID: model.selectedModelName
            ) { option in
                model.selectedModelName = option.id
                activeSelector = nil
            }
        case .workspace:
            EmptyView()
        }
    }

    private func newTaskModeDescription(_ mode: ComposerMode) -> String {
        switch mode {
        case .ask:
            return "Conversation-first research and synthesis."
        case .agent:
            return "Longer-running automation and task execution."
        case .edit:
            return "Files, code, and implementation work."
        }
    }

    private func modelSubtitle(for name: String) -> String {
        switch name {
        case "Codex default":
            return "Use the model configured in the signed-in Codex account."
        case "GPT-5.4-mini":
            return "Lower-latency automation and lighter task runs."
        default:
            return "Higher-capability planning, orchestration, and mixed workflows."
        }
    }
}

private struct CommandPaletteSheet: View {
    @ObservedObject var model: AppModel
    @FocusState private var queryFocused: Bool

    var body: some View {
        let normalizedQuery = model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let projects = filterProjects(query: normalizedQuery)
        let schedules = filterSchedules(query: normalizedQuery)
        let conversations = filterConversations(query: normalizedQuery)

        VStack(alignment: .leading, spacing: 18) {
            Text("Search")
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)

            TextField("Projects, scheduled tasks, conversations", text: $model.searchQuery)
                .textFieldStyle(.plain)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(CoworkPalette.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(CoworkPalette.border, lineWidth: 1)
                )
                .focused($queryFocused)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchSection(title: "Projects", items: projects) { project in
                        model.searchPresented = false
                        model.selectProject(project.id)
                    } label: { project in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.name)
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.text)
                            Text(project.memorySummary.isEmpty ? project.instructions : project.memorySummary)
                                .font(CoworkTypography.cardMeta)
                                .foregroundStyle(CoworkPalette.muted)
                                .lineLimit(2)
                        }
                    }

                    searchSection(title: "Scheduled tasks", items: schedules) { task in
                        model.searchPresented = false
                        model.showScheduledTask(task.id)
                    } label: { task in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(displayTitle(for: task.name))
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.text)
                            Text(task.sourceDescription ?? task.taskSpec.objective)
                                .font(CoworkTypography.cardMeta)
                                .foregroundStyle(CoworkPalette.muted)
                                .lineLimit(2)
                        }
                    }

                    searchSection(title: "Conversations", items: conversations) { conversation in
                        model.searchPresented = false
                        model.openConversation(conversation.id)
                    } label: { conversation in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(conversation.title)
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.text)
                            Text(conversation.summary)
                                .font(CoworkTypography.cardMeta)
                                .foregroundStyle(CoworkPalette.muted)
                                .lineLimit(2)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                ChromeActionButton(title: "Close", accent: false) {
                    model.searchPresented = false
                }
            }
        }
        .padding(24)
        .frame(width: 720, height: 620)
        .background(CoworkPalette.canvas)
        .preferredColorScheme(.dark)
        .onAppear {
            queryFocused = true
        }
    }

    private func filterProjects(query: String) -> [Project] {
        guard !query.isEmpty else { return Array(model.pinnedProjects.prefix(6)) }
        return model.pinnedProjects.filter { project in
            project.name.localizedCaseInsensitiveContains(query) ||
            project.instructions.localizedCaseInsensitiveContains(query) ||
            project.memorySummary.localizedCaseInsensitiveContains(query)
        }
    }

    private func filterSchedules(query: String) -> [ScheduledTask] {
        guard !query.isEmpty else { return Array(model.schedules.prefix(6)) }
        return model.schedules.filter { task in
            task.name.localizedCaseInsensitiveContains(query) ||
            task.taskSpec.objective.localizedCaseInsensitiveContains(query) ||
            (task.sourceDescription?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private func filterConversations(query: String) -> [ConversationThread] {
        guard !query.isEmpty else { return Array(model.recentThreads.prefix(6)) }
        return model.recentThreads.filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(query) ||
            conversation.summary.localizedCaseInsensitiveContains(query)
        }
    }

    @ViewBuilder
    private func searchSection<Item: Identifiable, Label: View>(
        title: String,
        items: [Item],
        action: @escaping (Item) -> Void,
        @ViewBuilder label: @escaping (Item) -> Label
    ) -> some View {
        if items.isEmpty == false {
            VStack(alignment: .leading, spacing: 10) {
                Text(title.uppercased())
                    .font(CoworkTypography.cardMeta.weight(.semibold))
                    .foregroundStyle(CoworkPalette.muted)

                ForEach(items) { item in
                    Button {
                        action(item)
                    } label: {
                        label(item)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(CoworkPalette.panelRaised)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct ScheduleComposerSheet: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New scheduled task")
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)

            TextField("Name", text: $model.scheduleDraftName)
                .textFieldStyle(.plain)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(CoworkPalette.panelRaised)
                )

            TextEditor(text: $model.scheduleDraftObjective)
                .scrollContentBackground(.hidden)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .padding(12)
                .frame(height: 140)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(CoworkPalette.panelRaised)
                )

            VStack(alignment: .leading, spacing: 8) {
                Text("Task-specific instructions")
                    .font(CoworkTypography.cardMeta.weight(.semibold))
                    .foregroundStyle(CoworkPalette.muted)
                TextEditor(text: $model.scheduleDraftSystemInstructions)
                    .scrollContentBackground(.hidden)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.text)
                    .padding(12)
                    .frame(height: 110)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(CoworkPalette.panelRaised)
                    )
            }

            HStack(spacing: 12) {
                Picker("Project", selection: Binding(
                    get: { model.scheduleDraftProjectID ?? model.pinnedProjects.first?.id ?? UUID() },
                    set: { model.scheduleDraftProjectID = $0 }
                )) {
                    ForEach(model.pinnedProjects) { project in
                        Text(project.name).tag(project.id)
                    }
                }
                .pickerStyle(.menu)

                Picker("Cadence", selection: $model.scheduleDraftCadenceKind) {
                    ForEach(ScheduleDraftCadenceKind.allCases) { cadence in
                        Text(cadence.rawValue).tag(cadence)
                    }
                }
                .pickerStyle(.menu)
            }
            .font(CoworkTypography.cardBody)

            HStack(spacing: 12) {
                Stepper("Hour: \(model.scheduleDraftHour)", value: $model.scheduleDraftHour, in: 0...23)
                Stepper("Minute: \(model.scheduleDraftMinute)", value: $model.scheduleDraftMinute, in: 0...59, step: 5)
            }
            .font(CoworkTypography.cardBody)
            .foregroundStyle(CoworkPalette.text)

            if model.scheduleDraftCadenceKind == .weekly {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Weekdays")
                        .font(CoworkTypography.cardMeta.weight(.semibold))
                        .foregroundStyle(CoworkPalette.muted)
                    HStack(spacing: 8) {
                        ForEach(Array(zip([2, 3, 4, 5, 6], ["Mon", "Tue", "Wed", "Thu", "Fri"])), id: \.0) { value, title in
                            Button {
                                if model.scheduleDraftWeekdays.contains(value) {
                                    model.scheduleDraftWeekdays.remove(value)
                                } else {
                                    model.scheduleDraftWeekdays.insert(value)
                                }
                            } label: {
                                Text(title)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(model.scheduleDraftWeekdays.contains(value) ? CoworkPalette.canvas : CoworkPalette.text)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(model.scheduleDraftWeekdays.contains(value) ? CoworkPalette.accent : CoworkPalette.selection)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else if model.scheduleDraftCadenceKind == .monthly {
                Stepper("Day of month: \(model.scheduleDraftMonthDay)", value: $model.scheduleDraftMonthDay, in: 1...28)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.text)
            }

            HStack {
                Spacer()
                ChromeActionButton(title: "Cancel", accent: false) {
                    model.scheduleComposerPresented = false
                }
                ChromeActionButton(title: "Create schedule", accent: true) {
                    Task { await model.createScheduleFromDraft() }
                }
            }
        }
        .padding(24)
        .frame(width: 700)
        .background(CoworkPalette.canvas)
        .preferredColorScheme(.dark)
    }
}

private struct ScheduledTaskDetailPageView: View {
    @ObservedObject var model: AppModel
    let task: ScheduledTask
    let timestampStyle: Date.FormatStyle

    var body: some View {
        let localRuns = model.scheduleRuns(task.id)
        let importedConversations = model.recoveredScheduleConversations(task.id)

        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Button {
                    model.showScheduledPage()
                } label: {
                    Label("All scheduled tasks", systemImage: "chevron.left")
                        .font(CoworkTypography.cardBody)
                        .foregroundStyle(CoworkPalette.muted)
                }
                .buttonStyle(.plain)

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(displayTitle(for: task.name))
                            .font(CoworkTypography.pageTitle)
                            .foregroundStyle(CoworkPalette.text)
                        Text(task.sourceDescription ?? task.taskSpec.objective)
                            .font(CoworkTypography.pageSubtitle)
                            .foregroundStyle(CoworkPalette.muted)
                            .frame(maxWidth: 820, alignment: .leading)

                        HStack(spacing: 12) {
                            statusPill(
                                title: task.enabled ? "Active" : "Needs review",
                                tint: task.enabled ? CoworkPalette.success : CoworkPalette.warning,
                                icon: task.enabled ? "clock" : "exclamationmark.triangle"
                            )
                            Text("Next run: \(nextRunText(task))")
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.muted)
                        }
                    }

                    Spacer()

                    ChromeActionButton(title: "Run now", accent: true) {
                        Task { await model.runScheduledTaskNow(task.id) }
                    }
                }

                Rectangle()
                    .fill(CoworkPalette.border.opacity(0.9))
                    .frame(height: 1)

                HStack(alignment: .top, spacing: 34) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("History")
                            .font(CoworkTypography.sectionTitle)
                            .foregroundStyle(CoworkPalette.muted)

                        if localRuns.isEmpty && importedConversations.isEmpty {
                            EmptyCard(
                                title: "No local run history yet",
                                summary: "Imported Claude schedules did not expose structured run history for this task yet, so history starts when this app can recover Cowork transcripts or queue local runs."
                            )
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                if importedConversations.isEmpty == false {
                                    VStack(spacing: 0) {
                                        ForEach(importedConversations) { conversation in
                                            Button {
                                                model.openConversation(conversation.id)
                                            } label: {
                                                HStack(alignment: .top, spacing: 16) {
                                                    VStack(alignment: .leading, spacing: 6) {
                                                        Text(conversation.lastActivityAt.formatted(timestampStyle))
                                                            .font(CoworkTypography.cardBody)
                                                            .foregroundStyle(CoworkPalette.text)
                                                        Text(conversation.summary)
                                                            .font(CoworkTypography.cardMeta)
                                                            .foregroundStyle(CoworkPalette.muted)
                                                            .lineLimit(2)
                                                    }

                                                    Spacer(minLength: 0)

                                                    Text("Imported")
                                                        .font(CoworkTypography.cardBody)
                                                        .foregroundStyle(CoworkPalette.muted)
                                                }
                                                .padding(.vertical, 18)
                                            }
                                            .buttonStyle(.plain)

                                            if conversation.id != importedConversations.last?.id || localRuns.isEmpty == false {
                                                Divider().overlay(CoworkPalette.border)
                                            }
                                        }
                                    }
                                }

                                if localRuns.isEmpty == false {
                                    VStack(spacing: 0) {
                                        ForEach(localRuns) { run in
                                            Button {
                                                model.openRunConversation(run.id)
                                            } label: {
                                                HStack(alignment: .top, spacing: 16) {
                                                    Text(run.updatedAt.formatted(timestampStyle))
                                                        .font(CoworkTypography.cardBody)
                                                        .foregroundStyle(CoworkPalette.text)
                                                        .frame(width: 220, alignment: .leading)

                                                    Spacer(minLength: 0)

                                                    HStack(spacing: 8) {
                                                        if isRunInFlight(run.state) {
                                                            ProgressView()
                                                                .controlSize(.small)
                                                                .tint(runStateTint(run.state))
                                                        } else {
                                                            Image(systemName: runStateIcon(run.state))
                                                        }
                                                        Text(runStateLabel(run.state))
                                                    }
                                                    .font(CoworkTypography.cardBody)
                                                    .foregroundStyle(runStateTint(run.state))
                                                    .frame(width: 148, alignment: .trailing)
                                                }
                                                .padding(.vertical, 18)
                                            }
                                            .buttonStyle(.plain)

                                            if run.id != localRuns.last?.id {
                                                Divider().overlay(CoworkPalette.border)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                            .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(CoworkPalette.border, lineWidth: 1)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 18) {
                        Text("Instructions")
                            .font(CoworkTypography.sectionTitle)
                            .foregroundStyle(CoworkPalette.muted)

                        PanelCard(title: "Workflow") {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(task.taskSpec.objective)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.text)

                                if let taskInstructions = task.taskSpec.systemInstructions,
                                   taskInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Task-specific instructions")
                                            .font(CoworkTypography.cardMeta.weight(.semibold))
                                            .foregroundStyle(CoworkPalette.muted)
                                        Text(taskInstructions)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }
                                }

                                if let importNotes = task.importNotes, !importNotes.isEmpty {
                                    Text(importNotes)
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.muted)
                                }

                                if let origin = task.origin {
                                    Text("Imported from \(origin.system) · \(origin.identifier)")
                                        .font(CoworkTypography.cardMeta)
                                        .foregroundStyle(CoworkPalette.muted)
                                }
                            }
                        }

                        PanelCard(title: "Cadence") {
                            VStack(alignment: .leading, spacing: 10) {
                                detailLine("Project", model.projectName(for: task.taskSpec.projectID))
                                detailLine("Schedule", cadenceText(for: task))
                                detailLine("Power", task.powerPolicy.rawValue.replacingOccurrences(of: "_", with: " "))
                                detailLine("Retry budget", "\(task.retryBudget)")
                                detailLine("Max runtime", formattedDuration(task.maxRuntime))
                            }
                        }
                    }
                    .frame(width: 360)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(CoworkTypography.cardMeta)
                .foregroundStyle(CoworkPalette.muted)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
        }
    }
}

private struct ConversationDetailPageView: View {
    @ObservedObject var model: AppModel
    let conversation: ConversationThread
    let relativeStyle: RelativeDateTimeFormatter
    let timestampStyle: Date.FormatStyle
    @State private var replyText = ""

    var body: some View {
        let project = model.conversationProject(conversation)
        let run = model.conversationRun(conversation)
        let schedule = model.conversationSchedule(conversation)
        let artifacts = model.conversationArtifacts(conversation)
        let events = model.conversationEvents(conversation)
        let threadCanReply = conversation.sourceRunID != nil

        ScrollView {
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 22) {
                    Button {
                        model.closeConversation()
                    } label: {
                        Label(backLabel(schedule: schedule, run: run), systemImage: "chevron.left")
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.muted)
                    }
                    .buttonStyle(.plain)

                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(conversation.title)
                                .font(CoworkTypography.pageTitle)
                                .foregroundStyle(CoworkPalette.text)

                            Text(headerSubtitle(project: project, run: run, schedule: schedule))
                                .font(CoworkTypography.pageSubtitle)
                                .foregroundStyle(CoworkPalette.muted)
                                .frame(maxWidth: 780, alignment: .leading)
                        }

                        Spacer()

                        if let project {
                            ChromeActionButton(title: project.name, accent: false) {
                                model.selectProject(project.id)
                            }
                        }
                    }

                    ThreadDocumentSurface(
                        messages: conversation.messages,
                        timestampStyle: timestampStyle,
                        compact: false
                    )

                    if threadCanReply {
                        ThreadReplyComposer(
                            text: $replyText,
                            title: "Send a follow-up",
                            placeholder: "Continue this thread with another instruction, correction, or question.",
                            actionTitle: "Send"
                        ) {
                            let draft = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !draft.isEmpty else {
                                return
                            }
                            replyText = ""
                            Task { await model.reply(in: conversation.id, prompt: draft) }
                        }
                    }

                    if artifacts.isEmpty == false {
                        PanelCard(title: "Artifacts") {
                            VStack(spacing: 12) {
                                ForEach(artifacts) { artifact in
                                    HStack(alignment: .top, spacing: 14) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 18, weight: .medium))
                                            .foregroundStyle(CoworkPalette.muted)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(artifact.title)
                                                .font(CoworkTypography.cardBody)
                                                .foregroundStyle(CoworkPalette.text)
                                            Text(relativeStyle.localizedString(for: artifact.updatedAt, relativeTo: Date()))
                                                .font(CoworkTypography.cardMeta)
                                                .foregroundStyle(CoworkPalette.muted)
                                        }

                                        Spacer()

                                        Button("Open") {
                                            model.openArtifact(artifact)
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(CoworkPalette.text)

                                        Button("Reveal") {
                                            model.revealArtifact(artifact)
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(CoworkPalette.muted)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(CoworkPalette.panelRaised)
                                    )
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: 1_020, alignment: .leading)

                VStack(spacing: 16) {
                    PanelCard(title: "Session") {
                        VStack(alignment: .leading, spacing: 10) {
                            detailLine("Project", project?.name ?? "Unknown")
                            detailLine("Kind", sessionKind(run: run, schedule: schedule))
                            if let run {
                                detailLine("State", runStateLabel(run.state))
                                detailLine("Started", run.createdAt.formatted(timestampStyle))
                                detailLine("Updated", run.updatedAt.formatted(timestampStyle))
                            }
                            if let schedule {
                                detailLine("Schedule", displayTitle(for: schedule.name))
                                detailLine("Cadence", cadenceText(for: schedule))
                            }
                        }
                    }

                    if events.isEmpty == false {
                        PanelCard(title: "Timeline") {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(events.prefix(12)) { event in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(event.message)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.text)
                                        Text(event.timestamp.formatted(timestampStyle))
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }

                                    if event.id != events.prefix(12).last?.id {
                                        Divider().overlay(CoworkPalette.border)
                                    }
                                }
                            }
                        }
                    }

                    if let schedule {
                        PanelCard(title: "Scheduled task") {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(schedule.taskSpec.objective)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.text)
                                ChromeActionButton(title: "Open schedule", accent: false) {
                                    model.showScheduledTask(schedule.id)
                                }
                            }
                        }
                    }
                }
                .frame(width: 300)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
    }

    private func backLabel(schedule: ScheduledTask?, run: TaskRun?) -> String {
        if schedule != nil {
            return "Back to scheduled task"
        }
        if run != nil {
            return "Back to project"
        }
        return "Back"
    }

    private func headerSubtitle(project: Project?, run: TaskRun?, schedule: ScheduledTask?) -> String {
        var parts: [String] = []
        if let project {
            parts.append(project.name)
        }
        if conversation.isRecoveredImport {
            parts.append("Imported Claude Cowork session")
        }
        if let run {
            parts.append("Run · \(runStateLabel(run.state))")
        } else if schedule != nil {
            parts.append("Scheduled task session")
        }
        return parts.joined(separator: " · ")
    }

    private func sessionKind(run: TaskRun?, schedule: ScheduledTask?) -> String {
        if conversation.isRecoveredImport {
            return "Imported Cowork run"
        }
        if run != nil && schedule != nil {
            return "Scheduled run"
        }
        if run != nil {
            return "Manual run"
        }
        if schedule != nil {
            return "Scheduled task"
        }
        return "Conversation"
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(CoworkTypography.cardMeta)
                .foregroundStyle(CoworkPalette.muted)
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
        }
    }
}

private struct DispatchPageView: View {
    @ObservedObject var model: AppModel
    let relativeStyle: RelativeDateTimeFormatter

    var body: some View {
        let conversations = model.dispatchConversations()
        let selectedConversation = model.selectedDispatchConversation

        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                ClaudePageHeader(
                    title: "Dispatch",
                    subtitle: "Dispatch is the background thread for manual tasks. It should feel like a continuous control surface, not a separate dashboard of finished runs.",
                    trailing: {
                        HStack(spacing: 12) {
                            ChromeActionButton(title: "New task", accent: false) {
                                model.showNewTaskPage()
                            }
                            ChromeActionButton(title: "Refresh", accent: false) {
                                Task { try? await model.refresh() }
                            }
                        }
                    }
                )

                if conversations.isEmpty {
                    EmptyCard(
                        title: "No dispatched tasks yet",
                        summary: "Launch a task from the new-task flow or a project composer. It will land here as a readable background session."
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(conversations) { conversation in
                                let run = model.conversationRun(conversation)
                                Button {
                                    model.selectDispatchConversation(conversation.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Text(conversation.title)
                                                .font(CoworkTypography.cardTitle)
                                                .foregroundStyle(CoworkPalette.text)
                                            Spacer()
                                            if let run {
                                                statusPill(
                                                    title: runStateLabel(run.state),
                                                    tint: runStateTint(run.state),
                                                    icon: isRunInFlight(run.state) ? "clock" : runStateIcon(run.state)
                                                )
                                            }
                                        }

                                        Text(conversation.summary)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.muted)
                                            .lineLimit(2)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        Text(relativeStyle.localizedString(for: conversation.lastActivityAt, relativeTo: Date()))
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }
                                    .padding(16)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(model.dispatchSelectedConversationID == conversation.id ? CoworkPalette.selection : CoworkPalette.panel)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(CoworkPalette.border, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(width: 430)
            .padding(.horizontal, 32)
            .padding(.vertical, 32)

            Rectangle()
                .fill(CoworkPalette.border)
                .frame(width: 1)

            Group {
                if let selectedConversation {
                    DispatchConversationDetailView(
                        model: model,
                        conversation: selectedConversation,
                        relativeStyle: relativeStyle
                    )
                    .id(selectedConversation.id)
                    .transition(CoworkMotion.pageTransition)
                } else {
                    EmptyWorkspaceView()
                        .transition(CoworkMotion.pageTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(CoworkMotion.page, value: model.dispatchSelectedConversationID)
        }
    }

    private func processIndicator(_ state: BackgroundProcessState) -> some View {
        ZStack {
            Circle()
                .fill(CoworkPalette.selection)
                .frame(width: 42, height: 42)

            switch state {
            case .running:
                ProgressView()
                    .controlSize(.small)
                    .tint(CoworkPalette.text)
            case .completed:
                Image(systemName: "checkmark")
                    .foregroundStyle(CoworkPalette.success)
            case .failed:
                Image(systemName: "xmark")
                    .foregroundStyle(CoworkPalette.warning)
            case .queued:
                Image(systemName: "clock")
                    .foregroundStyle(CoworkPalette.muted)
            }
        }
    }

    private func pillTint(for state: BackgroundProcessState) -> Color {
        switch state {
        case .queued:
            return CoworkPalette.muted
        case .running:
            return CoworkPalette.success
        case .completed:
            return CoworkPalette.success
        case .failed:
            return CoworkPalette.warning
        }
    }
}

private struct DispatchConversationDetailView: View {
    @ObservedObject var model: AppModel
    let conversation: ConversationThread
    let relativeStyle: RelativeDateTimeFormatter
    @State private var replyText = ""

    var body: some View {
        let project = model.conversationProject(conversation)
        let run = model.conversationRun(conversation)
        let artifacts = model.conversationArtifacts(conversation)
        let events = model.conversationEvents(conversation)
        let threadCanReply = conversation.sourceRunID != nil

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(conversation.title)
                            .font(CoworkTypography.pageTitle)
                            .foregroundStyle(CoworkPalette.text)
                        Text(project?.name ?? "No project")
                            .font(CoworkTypography.pageSubtitle)
                            .foregroundStyle(CoworkPalette.muted)
                    }

                    Spacer()

                    HStack(spacing: 12) {
                        if let linkedProcessID = conversation.linkedProcessID,
                           let process = model.backgroundProcesses.first(where: { $0.id == linkedProcessID }),
                           (process.state == .queued || process.state == .running) {
                            ChromeActionButton(title: "Complete", accent: false) {
                                Task { await model.completeProcess(process.id) }
                            }
                            ChromeActionButton(title: "Fail", accent: false) {
                                Task { await model.failProcess(process.id) }
                            }
                        }

                        ChromeActionButton(title: "Open full thread", accent: false) {
                            model.openConversation(conversation.id)
                        }
                    }
                }

                if let run {
                    HStack(spacing: 12) {
                        statusPill(
                            title: runStateLabel(run.state),
                            tint: runStateTint(run.state),
                            icon: isRunInFlight(run.state) ? "clock" : runStateIcon(run.state)
                        )
                        Text("Updated \(relativeStyle.localizedString(for: run.updatedAt, relativeTo: Date()))")
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.muted)
                    }
                }

                ThreadDocumentSurface(
                    messages: conversation.messages,
                    timestampStyle: .init(date: .abbreviated, time: .shortened),
                    compact: false
                )

                if threadCanReply {
                    ThreadReplyComposer(
                        text: $replyText,
                        title: "Send another message",
                        placeholder: "Queue a follow-up into this Dispatch thread.",
                        actionTitle: "Send"
                    ) {
                        let draft = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !draft.isEmpty else {
                            return
                        }
                        replyText = ""
                        Task { await model.reply(in: conversation.id, prompt: draft) }
                    }
                }

                if artifacts.isEmpty == false {
                    PanelCard(title: "Artifacts") {
                        VStack(spacing: 12) {
                            ForEach(artifacts) { artifact in
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(artifact.title)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.text)
                                        Text(relativeStyle.localizedString(for: artifact.updatedAt, relativeTo: Date()))
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }
                                    Spacer()
                                    Button("Open") {
                                        model.openArtifact(artifact)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(CoworkPalette.text)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(CoworkPalette.panelRaised)
                                )
                            }
                        }
                    }
                }

                if events.isEmpty == false {
                    PanelCard(title: "Timeline") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(events.suffix(8)) { event in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.message)
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.text)
                                    Text(relativeStyle.localizedString(for: event.timestamp, relativeTo: Date()))
                                        .font(CoworkTypography.cardMeta)
                                        .foregroundStyle(CoworkPalette.muted)
                                }
                                if event.id != events.suffix(8).last?.id {
                                    Divider().overlay(CoworkPalette.border)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
    }
}

struct CustomizePageView: View {
    @ObservedObject var model: AppModel
    let timestampStyle: Date.FormatStyle
    @State private var generalInstructionsDraft = ""
    @State private var marketplaceSourceDraft = ""
    @State private var marketplaceRefDraft = ""
    @State private var marketplaceSparseDraft = ""
    @State private var mcpTransportMode = "command"
    @State private var mcpNameDraft = ""
    @State private var mcpCommandDraft = ""
    @State private var mcpArgumentsDraft = ""
    @State private var mcpEnvironmentDraft = ""
    @State private var mcpURLDraft = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ClaudePageHeader(
                    title: "Codex runtime",
                    subtitle: "Manage the real ChatGPT-backed Codex runtime, MCP registry, plugin marketplaces, and instruction scopes that power this app.",
                    trailing: {
                        HStack(spacing: 12) {
                            ChromeActionButton(title: model.mcpValidationInProgress ? "Validating..." : "Validate MCP", accent: false) {
                                Task { await model.validateCodexMCPServers() }
                            }
                            ChromeActionButton(title: "Upgrade marketplaces", accent: false) {
                                Task { await model.upgradeCodexMarketplace() }
                            }
                            ChromeActionButton(title: model.isImporting ? "Importing..." : "Reimport Claude", accent: false) {
                                Task { await model.reimportClaude() }
                            }
                            ChromeActionButton(title: "Refresh", accent: false) {
                                Task { try? await model.refresh() }
                            }
                        }
                    }
                )

                HStack(alignment: .top, spacing: 22) {
                    PanelCard(title: "Codex account") {
                        VStack(alignment: .leading, spacing: 14) {
                            metricRow(label: "Status", value: model.codexAccount.statusLine)
                            metricRow(label: "Binary", value: model.codexAccount.binaryPath ?? "Not found")
                            metricRow(label: "Default model", value: model.codexAccount.defaultModelName ?? "Codex default")

                            HStack(spacing: 12) {
                                ChromeActionButton(title: model.codexAccount.isLoggedIn ? "Re-connect" : "Sign in with ChatGPT", accent: true) {
                                    Task { await model.connectCodexAccount() }
                                }
                                ChromeActionButton(title: "Open Codex", accent: false) {
                                    Task { await model.openCodexApp() }
                                }
                            }

                            if !model.codexWarnings.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Runtime warnings")
                                        .font(CoworkTypography.cardMeta.weight(.semibold))
                                        .foregroundStyle(CoworkPalette.muted)
                                    ForEach(model.codexWarnings, id: \.self) { warning in
                                        Text(warning)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(title: "Instruction scopes") {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("General system instructions")
                                .font(CoworkTypography.cardMeta.weight(.semibold))
                                .foregroundStyle(CoworkPalette.muted)
                            TextEditor(text: $generalInstructionsDraft)
                                .scrollContentBackground(.hidden)
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.text)
                                .padding(12)
                                .frame(minHeight: 160)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(CoworkPalette.panelRaised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(CoworkPalette.border, lineWidth: 1)
                                )

                            VStack(alignment: .leading, spacing: 10) {
                                instructionScopeLine(title: "General", value: "Editable here and injected into every Codex-backed run.")
                                instructionScopeLine(title: "Project", value: "Editable from each project’s Instructions panel.")
                                instructionScopeLine(title: "Task", value: "Supported on quick tasks, new tasks, scheduled tasks, and the project composer.")
                            }

                            HStack {
                                Spacer()
                                ChromeActionButton(title: "Save instructions", accent: true) {
                                    Task { await model.saveGeneralSystemInstructions(generalInstructionsDraft) }
                                }
                            }
                        }
                    }
                    .frame(width: 420)
                }

                HStack(alignment: .top, spacing: 22) {
                    PanelCard(title: "Codex MCP registry") {
                        VStack(alignment: .leading, spacing: 14) {
                            if model.codexMCPServers.isEmpty {
                                Text("No Codex MCP servers are configured yet.")
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                            } else {
                                ForEach(model.codexMCPServers) { server in
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(alignment: .top) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(server.name)
                                                    .font(CoworkTypography.cardTitle)
                                                    .foregroundStyle(CoworkPalette.text)
                                                Text("\(server.transport) · \(server.endpointSummary)")
                                                    .font(CoworkTypography.cardMeta)
                                                    .foregroundStyle(CoworkPalette.muted)
                                            }
                                            Spacer()
                                            statusPill(title: server.status.capitalized, tint: server.enabled ? CoworkPalette.success : CoworkPalette.warning, icon: server.enabled ? "clock" : "exclamationmark.triangle")
                                        }

                                        HStack(spacing: 12) {
                                            Text("Auth: \(server.auth)")
                                                .font(CoworkTypography.cardMeta)
                                                .foregroundStyle(CoworkPalette.muted)
                                            Spacer()
                                            Button("Remove") {
                                                Task { await model.removeCodexMCPServer(named: server.name) }
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(CoworkPalette.muted)
                                        }
                                    }

                                    if server.id != model.codexMCPServers.last?.id {
                                        Divider().overlay(CoworkPalette.border)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(title: "Add MCP server") {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("Transport", selection: $mcpTransportMode) {
                                Text("Command").tag("command")
                                Text("URL").tag("url")
                            }
                            .pickerStyle(.segmented)

                            labeledTextField("Name", text: $mcpNameDraft)

                            if mcpTransportMode == "url" {
                                labeledTextField("URL", text: $mcpURLDraft)
                            } else {
                                labeledTextField("Command", text: $mcpCommandDraft)
                                labeledTextField("Arguments", text: $mcpArgumentsDraft, placeholder: "--flag value --other")
                                labeledTextField("Environment", text: $mcpEnvironmentDraft, placeholder: "KEY=VALUE, OTHER=value")
                            }

                            HStack {
                                Spacer()
                                ChromeActionButton(title: "Add server", accent: true) {
                                    Task {
                                        if mcpTransportMode == "url" {
                                            await model.addCodexMCPServer(.url(name: mcpNameDraft, url: mcpURLDraft))
                                        } else {
                                            await model.addCodexMCPServer(
                                                .command(
                                                    name: mcpNameDraft,
                                                    command: mcpCommandDraft,
                                                    arguments: parsedArguments(from: mcpArgumentsDraft),
                                                    environment: parsedEnvironment(from: mcpEnvironmentDraft)
                                                )
                                            )
                                        }
                                        clearMCPDraft()
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 420)
                }

                HStack(alignment: .top, spacing: 22) {
                    PanelCard(title: "Plugin marketplaces") {
                        VStack(alignment: .leading, spacing: 14) {
                            if model.codexMarketplaces.isEmpty {
                                Text("No additional marketplaces are configured beyond what Codex exposes locally.")
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                            } else {
                                ForEach(model.codexMarketplaces) { marketplace in
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(marketplace.name)
                                                .font(CoworkTypography.cardTitle)
                                                .foregroundStyle(CoworkPalette.text)
                                            Spacer()
                                            Button("Remove") {
                                                Task { await model.removeCodexMarketplace(marketplace.name) }
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(CoworkPalette.muted)
                                        }
                                        Text("\(marketplace.sourceType) · \(marketplace.source)")
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.muted)
                                        if let lastUpdated = marketplace.lastUpdated {
                                            Text("Updated \(lastUpdated)")
                                                .font(CoworkTypography.cardMeta)
                                                .foregroundStyle(CoworkPalette.muted)
                                        }
                                    }

                                    if marketplace.id != model.codexMarketplaces.last?.id {
                                        Divider().overlay(CoworkPalette.border)
                                    }
                                }
                            }

                            if model.codexPlugins.isEmpty == false {
                                Divider().overlay(CoworkPalette.border)
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Enabled plugins")
                                        .font(CoworkTypography.cardMeta.weight(.semibold))
                                        .foregroundStyle(CoworkPalette.muted)
                                    ForEach(model.codexPlugins) { plugin in
                                        HStack {
                                            Text(plugin.key)
                                                .font(CoworkTypography.cardBody)
                                                .foregroundStyle(CoworkPalette.text)
                                            Spacer()
                                            statusPill(title: plugin.enabled ? "Enabled" : "Disabled", tint: plugin.enabled ? CoworkPalette.success : CoworkPalette.warning, icon: plugin.enabled ? "checkmark" : "xmark")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(title: "Add marketplace") {
                        VStack(alignment: .leading, spacing: 14) {
                            labeledTextField("Source", text: $marketplaceSourceDraft, placeholder: "owner/repo, URL, or local directory")
                            labeledTextField("Ref", text: $marketplaceRefDraft, placeholder: "Optional git ref")
                            labeledTextField("Sparse path", text: $marketplaceSparseDraft, placeholder: "Optional subdirectory")
                            HStack {
                                Spacer()
                                ChromeActionButton(title: "Add marketplace", accent: true) {
                                    Task {
                                        await model.addCodexMarketplace(
                                            source: marketplaceSourceDraft,
                                            ref: marketplaceRefDraft,
                                            sparsePath: marketplaceSparseDraft
                                        )
                                        marketplaceSourceDraft = ""
                                        marketplaceRefDraft = ""
                                        marketplaceSparseDraft = ""
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 420)
                }

                HStack(alignment: .top, spacing: 22) {
                    PanelCard(title: "MCP runtime validation") {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Probe every configured Codex MCP server with a real initialize handshake. This surfaces the difference between configured, reachable, and actually usable.")
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.muted)

                            if let lastMCPValidationAt = model.lastMCPValidationAt {
                                Text("Last validation \(lastMCPValidationAt.formatted(timestampStyle))")
                                    .font(CoworkTypography.cardMeta)
                                    .foregroundStyle(CoworkPalette.muted)
                            }

                            if model.mcpValidationResults.isEmpty {
                                Text("No live MCP validation results yet. Run Validate MCP to probe the installed servers.")
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                            } else {
                                ForEach(model.mcpValidationResults) { result in
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(alignment: .top) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(result.name)
                                                    .font(CoworkTypography.cardTitle)
                                                    .foregroundStyle(CoworkPalette.text)
                                                Text("\(result.transport) · \(result.summary)")
                                                    .font(CoworkTypography.cardMeta)
                                                    .foregroundStyle(CoworkPalette.muted)
                                            }
                                            Spacer()
                                            statusPill(
                                                title: result.status.rawValue.capitalized,
                                                tint: validationTint(for: result.status),
                                                icon: validationIcon(for: result.status)
                                            )
                                        }

                                        HStack(spacing: 18) {
                                            metricBadge(label: "Tools", value: "\(result.toolCount)")
                                            metricBadge(label: "Prompts", value: "\(result.promptCount)")
                                            metricBadge(label: "Resources", value: "\(result.resourceCount)")
                                        }

                                        Text(result.detail)
                                            .font(CoworkTypography.cardBody)
                                            .foregroundStyle(CoworkPalette.text.opacity(0.9))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    if result.id != model.mcpValidationResults.last?.id {
                                        Divider().overlay(CoworkPalette.border)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    PanelCard(title: "Browser extension scaffold") {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("The Chromium connector scaffold is designed around hidden automation tabs, tab groups, DOM reads/writes, debugger access, and an ask-vs-skip permission mode.")
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.muted)

                            instructionScopeLine(title: "Permissions", value: "tabs, tabGroups, sidePanel, scripting, debugger, downloads, webNavigation, storage, nativeMessaging, and host access on all URLs.")
                            instructionScopeLine(title: "Execution model", value: "Codex Cowork can reserve its own tab group so browser work continues while your personal tabs stay in focus.")
                            instructionScopeLine(title: "Control modes", value: "Ask mode requests approval for each destructive browser action. Skip mode lets background automations proceed automatically.")

                            HStack(spacing: 12) {
                                ChromeActionButton(title: "Reveal extension", accent: false) {
                                    model.revealBrowserExtension()
                                }
                                ChromeActionButton(title: "Open guide", accent: true) {
                                    model.openBrowserExtensionGuide()
                                }
                            }
                        }
                    }
                    .frame(width: 420)
                }

                HStack(alignment: .top, spacing: 22) {
                    PanelCard(title: "Imported Claude-compatible servers") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(model.compatibleExtensions) { extensionRecord in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(extensionRecord.displayName)
                                                .font(CoworkTypography.cardTitle)
                                                .foregroundStyle(CoworkPalette.text)
                                            Text("\(extensionRecord.sourceKind.rawValue) · \(extensionRecord.launchCommand ?? "review required")")
                                                .font(CoworkTypography.cardMeta)
                                                .foregroundStyle(CoworkPalette.muted)
                                        }
                                        Spacer()
                                        if extensionRecord.launchCommand != nil {
                                            ChromeActionButton(title: "Install in Codex", accent: false) {
                                                Task { await model.installCompatibleExtensionInCodex(extensionRecord) }
                                            }
                                        }
                                    }
                                    Text(extensionRecord.compatibilityNotes)
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.muted)
                                    if !extensionRecord.toolDescriptors.isEmpty {
                                        Text(extensionRecord.toolDescriptors.map(\.name).joined(separator: ", "))
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.text.opacity(0.86))
                                    }
                                }

                                if extensionRecord.id != model.compatibleExtensions.last?.id {
                                    Divider().overlay(CoworkPalette.border)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 18) {
                        PanelCard(title: "Permissions") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(model.permissionGrants) { grant in
                                    Text(permissionLabel(for: grant))
                                        .font(CoworkTypography.cardBody)
                                        .foregroundStyle(CoworkPalette.text)
                                }
                            }
                        }

                        PanelCard(title: "Validation status") {
                            VStack(alignment: .leading, spacing: 12) {
                                metricRow(label: "MCP marketplaces", value: model.codexMarketplaces.isEmpty ? "Codex CLI support detected; no extra marketplace added yet." : "Supported and configured in Codex.")
                                metricRow(label: "General instructions", value: "Supported")
                                metricRow(label: "Project instructions", value: "Supported")
                                metricRow(label: "Task instructions", value: "Supported")
                                metricRow(label: "Projects", value: "\(model.projects.count)")
                                metricRow(label: "Schedules", value: "\(model.schedules.count)")
                                metricRow(label: "Codex MCP servers", value: "\(model.codexMCPServers.count)")
                                metricRow(label: "Imported extensions", value: "\(model.compatibleExtensions.count)")
                                if let lastMCPValidationAt = model.lastMCPValidationAt {
                                    Text("MCP validation refreshed \(lastMCPValidationAt.formatted(timestampStyle))")
                                        .font(CoworkTypography.cardMeta)
                                        .foregroundStyle(CoworkPalette.muted)
                                }
                                if let lastRefreshAt = model.lastRefreshAt {
                                    Text("Last refresh \(lastRefreshAt.formatted(timestampStyle))")
                                        .font(CoworkTypography.cardMeta)
                                        .foregroundStyle(CoworkPalette.muted)
                                }
                                Text(model.statusMessage)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                            }
                        }
                    }
                    .frame(width: 420)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .onAppear {
            generalInstructionsDraft = model.appConfiguration.generalSystemInstructions
        }
        .onChange(of: model.appConfiguration.generalSystemInstructions) { _, newValue in
            generalInstructionsDraft = newValue
        }
    }

    private func permissionLabel(for grant: PermissionGrant) -> String {
        let scopeValue = grant.scope.value ?? "global"
        return "\(grant.actionClass.rawValue) · \(grant.approvalMode.rawValue) · \(grant.scope.type.rawValue): \(scopeValue)"
    }

    private func metricRow(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.muted)
                .frame(width: 132, alignment: .leading)
            Spacer()
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .multilineTextAlignment(.trailing)
        }
    }

    private func instructionScopeLine(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(CoworkTypography.cardMeta.weight(.semibold))
                .foregroundStyle(CoworkPalette.muted)
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
        }
    }

    private func labeledTextField(_ title: String, text: Binding<String>, placeholder: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(CoworkTypography.cardMeta.weight(.semibold))
                .foregroundStyle(CoworkPalette.muted)
            TextField(placeholder ?? title, text: text)
                .textFieldStyle(.plain)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(CoworkPalette.panelRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(CoworkPalette.border, lineWidth: 1)
                )
        }
    }

    private func parsedArguments(from value: String) -> [String] {
        value
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private func parsedEnvironment(from value: String) -> [String: String] {
        var environment: [String: String] = [:]
        let components = value.split(separator: ",", omittingEmptySubsequences: true)
        for component in components {
            let pair = component.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else {
                continue
            }
            let key = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let itemValue = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty == false && itemValue.isEmpty == false {
                environment[key] = itemValue
            }
        }
        return environment
    }

    private func clearMCPDraft() {
        mcpNameDraft = ""
        mcpCommandDraft = ""
        mcpArgumentsDraft = ""
        mcpEnvironmentDraft = ""
        mcpURLDraft = ""
    }

    private func validationTint(for status: MCPValidationStatus) -> Color {
        switch status {
        case .healthy:
            return CoworkPalette.success
        case .warning, .unsupported:
            return CoworkPalette.warning
        case .failed:
            return Color.red.opacity(0.85)
        }
    }

    private func validationIcon(for status: MCPValidationStatus) -> String {
        switch status {
        case .healthy:
            return "checkmark"
        case .warning, .unsupported:
            return "exclamationmark.triangle"
        case .failed:
            return "xmark"
        }
    }

    private func metricBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(CoworkTypography.cardMeta)
                .foregroundStyle(CoworkPalette.muted)
            Text(value)
                .font(CoworkTypography.cardBody.weight(.medium))
                .foregroundStyle(CoworkPalette.text)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(CoworkPalette.panelRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
    }
}

private struct AccountSheetView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Text("Codex account")
                    .font(CoworkTypography.cardTitle)
                    .foregroundStyle(CoworkPalette.text)
                Spacer()
                Button {
                    model.dismissAccountSheet()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(IconChromeButtonStyle())
                .keyboardShortcut(.cancelAction)
            }

            Text(model.codexAccount.statusLine)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .fixedSize(horizontal: false, vertical: true)

            accountLine("Binary", model.codexAccount.binaryPath ?? "Not found")
            accountLine("Default model", model.codexAccount.defaultModelName ?? "Codex default")
            accountLine("MCP servers", "\(model.codexMCPServers.count)")
            accountLine("Marketplaces", "\(model.codexMarketplaces.count)")

            if model.codexLoginInProgress {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Waiting for ChatGPT sign-in to complete...")
                        .font(CoworkTypography.cardBody)
                        .foregroundStyle(CoworkPalette.muted)
                }
            }

            HStack(spacing: 12) {
                ChromeActionButton(title: model.codexAccount.isLoggedIn ? "Re-connect" : "Sign in with ChatGPT", accent: true) {
                    Task { await model.connectCodexAccount() }
                }
                ChromeActionButton(title: "Open Codex", accent: false) {
                    Task { await model.openCodexApp() }
                }
                ChromeActionButton(title: "Refresh", accent: false) {
                    Task {
                        await model.refreshCodexAccountStatus(closeSheetOnSuccess: true)
                        if model.accountSheetPresented == false {
                            dismiss()
                        }
                    }
                }
                ChromeActionButton(title: "Close", accent: false) {
                    model.dismissAccountSheet()
                    dismiss()
                }
            }

            Spacer()
        }
        .padding(24)
        .frame(width: 640, height: 360, alignment: .topLeading)
        .background(CoworkPalette.canvas)
        .preferredColorScheme(.dark)
    }

    private func accountLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(CoworkTypography.cardMeta.weight(.semibold))
                .foregroundStyle(CoworkPalette.muted)
                .frame(width: 104, alignment: .leading)
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ProjectWorkspacePageView: View {
    @ObservedObject var model: AppModel
    let project: Project
    let relativeStyle: RelativeDateTimeFormatter
    let timestampStyle: Date.FormatStyle

    @FocusState private var composerFocused: Bool
    @State private var instructionsExpanded = false
    @State private var activeSelector: InlineSelectorKind?
    @State private var projectInstructionsDraft = ""

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 22) {
                    headerRow
                    if let conversation = activeProjectConversation {
                        conversationSection(conversation)
                            .transition(CoworkMotion.sectionTransition)
                        compactReplyComposer
                    }
                    if activeProjectConversation == nil {
                        composerCard
                        outputsSection
                        recentsSection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(CoworkMotion.section, value: activeProjectConversation?.id)

                VStack(spacing: 16) {
                    instructionsPanel
                    scheduledPanel
                    contextPanel
                    mcpPanel
                }
                .frame(width: 358)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .onChange(of: model.composerFocusNonce) { _, _ in
            composerFocused = true
        }
        .onAppear {
            projectInstructionsDraft = project.instructions
        }
        .onChange(of: project.instructions) { _, newValue in
            projectInstructionsDraft = newValue
        }
    }

    private var activeProjectConversation: ConversationThread? {
        guard let conversation = model.selectedConversation, conversation.projectID == project.id else {
            return nil
        }
        return conversation
    }

    private var headerRow: some View {
        HStack(alignment: .top) {
            Text(project.name)
                .font(CoworkTypography.pageTitle)
                .foregroundStyle(CoworkPalette.text)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: 820, alignment: .leading)

            Spacer()

            ChromeActionButton(title: "Dispatch", accent: false) {
                model.showDispatchPage()
            }
        }
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(CoworkPalette.panel)

                if model.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(activeProjectConversation == nil ? "What would you like to work on in this project?" : "Reply here or queue another task in this project.")
                        .font(CoworkTypography.composerPlaceholder)
                        .foregroundStyle(CoworkPalette.muted)
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                }

                TextEditor(text: $model.composerText)
                    .scrollContentBackground(.hidden)
                    .font(CoworkTypography.composer)
                    .foregroundStyle(CoworkPalette.text)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 64)
                    .background(Color.clear)
                    .focused($composerFocused)

                VStack(spacing: 0) {
                    Spacer()

                    if model.composerUtilityExpanded {
                        composerUtilityPanel
                            .padding(.horizontal, 18)
                            .padding(.bottom, 12)
                            .transition(CoworkMotion.sectionTransition)
                    }

                    HStack {
                        Button {
                            model.toggleComposerUtilityPanel()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(CoworkPalette.text.opacity(0.84))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button {
                            Task { await model.launchComposerTask() }
                        } label: {
                            HStack(spacing: 10) {
                                Text("Let’s go")
                                    .font(CoworkTypography.action)
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 17, weight: .bold))
                            }
                            .foregroundStyle(model.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CoworkPalette.muted : CoworkPalette.canvas)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(model.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CoworkPalette.selection : CoworkPalette.accent)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(model.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 18)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(CoworkPalette.border, lineWidth: 1)
            )
            .frame(minHeight: activeProjectConversation == nil ? 176 : 96)
            HStack(spacing: 18) {
                selectorButton(
                    kind: .workspace,
                    icon: "folder",
                    text: model.workspaceLabel(for: project)
                )
                selectorButton(
                    kind: .mode,
                    icon: "sparkles",
                    text: model.composerMode.rawValue
                )
                Spacer()
                selectorButton(
                    kind: .model,
                    icon: "cpu",
                    text: model.selectedModelName
                )
            }
            .padding(.horizontal, 8)

            if let activeSelector {
                inlineSelector(for: activeSelector)
                    .padding(.horizontal, 8)
                    .transition(CoworkMotion.sectionTransition)
            }
        }
        .animation(CoworkMotion.section, value: model.composerUtilityExpanded)
        .animation(CoworkMotion.section, value: activeSelector)
    }

    private var compactReplyComposer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reply")
                .font(CoworkTypography.sectionTitle)
                .foregroundStyle(CoworkPalette.muted)
            composerCard
        }
    }

    private var composerUtilityPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            utilityLine(icon: "folder", title: "Workspace", value: project.bookmarks.first?.displayPath ?? "No folder imported")
            utilityLine(icon: "bolt.horizontal", title: "Dispatch", value: "Tasks stay in the background and can be tracked in Dispatch.")
            utilityLine(icon: "puzzlepiece.extension", title: "MCP", value: "\(model.codexMCPServers.count) Codex MCP servers currently available")
            VStack(alignment: .leading, spacing: 6) {
                Text("Task-specific instructions")
                    .font(CoworkTypography.cardMeta)
                    .foregroundStyle(CoworkPalette.muted)
                TextEditor(text: $model.composerTaskSystemInstructions)
                    .scrollContentBackground(.hidden)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.text)
                    .padding(10)
                    .frame(minHeight: 92)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(CoworkPalette.canvas.opacity(0.9))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(CoworkPalette.border, lineWidth: 1)
                    )
            }
        }
        .padding(14)
        .background(CoworkPalette.panelRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
    }

    private func utilityLine(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(CoworkTypography.cardMeta)
                .foregroundStyle(CoworkPalette.muted)
            Text(value)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func conversationSection(_ conversation: ConversationThread) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(conversation.title)
                        .font(CoworkTypography.cardTitle)
                        .foregroundStyle(CoworkPalette.text)
                    if let run = model.conversationRun(conversation) {
                        Text("Updated \(relativeStyle.localizedString(for: run.updatedAt, relativeTo: Date()))")
                            .font(CoworkTypography.cardMeta)
                            .foregroundStyle(CoworkPalette.muted)
                    }
                }
                Spacer()
                Button("Open thread") {
                    model.openConversation(conversation.id)
                }
                .buttonStyle(.plain)
                .foregroundStyle(CoworkPalette.text)
                Button("Close") {
                    model.closeConversation()
                }
                .buttonStyle(.plain)
                .foregroundStyle(CoworkPalette.muted)
            }

            ThreadDocumentSurface(
                messages: conversation.messages,
                timestampStyle: timestampStyle,
                compact: false
            )
        }
    }

    private var outputsSection: some View {
        PanelCard(title: "Outputs") {
            let projectArtifacts = model.projectArtifacts(project.id)
            if projectArtifacts.isEmpty {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(CoworkPalette.canvas.opacity(0.86))
                    .frame(height: 180)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(CoworkPalette.border, lineWidth: 1)
                    )
                    .overlay(
                        VStack(spacing: 10) {
                            Image(systemName: "doc")
                                .font(.system(size: 38, weight: .light))
                                .foregroundStyle(CoworkPalette.muted)
                            Text("Outputs will appear here when a task exports artifacts or files.")
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.muted)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 320)
                        }
                    )
            } else {
                VStack(spacing: 10) {
                    ForEach(projectArtifacts.prefix(6)) { artifact in
                        HStack(alignment: .center, spacing: 14) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(CoworkPalette.muted)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(artifact.title)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.text)
                                Text("\(artifact.subtitle) · \(relativeStyle.localizedString(for: artifact.updatedAt, relativeTo: Date()))")
                                    .font(CoworkTypography.cardMeta)
                                    .foregroundStyle(CoworkPalette.muted)
                            }

                            Spacer()

                            Button("Open") {
                                model.openArtifact(artifact)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(CoworkPalette.text)

                            Button("Reveal") {
                                model.revealArtifact(artifact)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(CoworkPalette.muted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(CoworkPalette.canvas.opacity(0.86))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(CoworkPalette.border, lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recents")
                .font(CoworkTypography.sectionTitle)
                .foregroundStyle(CoworkPalette.muted)

            let conversations = model.projectConversations(project.id)
            if conversations.isEmpty {
                EmptyCard(
                    title: "No conversations yet",
                    summary: "Launch a task from the composer to create a conversation thread and a background run in Dispatch."
                )
            } else {
                VStack(spacing: 14) {
                    ForEach(conversations.prefix(6)) { conversation in
                        Button {
                            model.openConversation(conversation.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Label {
                                        Text(conversationLabel(conversation))
                                    } icon: {
                                        if linkedProcessIsRunning(conversation) {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else {
                                            Image(systemName: "clock")
                                        }
                                    }
                                    .font(CoworkTypography.cardMeta)
                                    .foregroundStyle(CoworkPalette.muted)

                                    Spacer()

                                    if conversation.runCount > 0 {
                                        Text("\(conversation.runCount) runs")
                                            .font(CoworkTypography.cardMeta)
                                            .foregroundStyle(CoworkPalette.muted)
                                    }
                                }

                                Text(conversation.title)
                                    .font(CoworkTypography.cardTitle)
                                    .foregroundStyle(CoworkPalette.text)

                                Text(conversation.summary)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                                    .lineLimit(3)

                                Text(relativeStyle.localizedString(for: conversation.lastActivityAt, relativeTo: Date()))
                                    .font(CoworkTypography.cardMeta)
                                    .foregroundStyle(CoworkPalette.muted)
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(CoworkPalette.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var instructionsPanel: some View {
        PanelCard(
            title: "Instructions",
            isExpanded: model.isInspectorPanelExpanded(.instructions),
            toggleAction: { model.toggleInspectorPanel(.instructions) }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $projectInstructionsDraft)
                    .scrollContentBackground(.hidden)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.text)
                    .padding(10)
                    .frame(minHeight: instructionsExpanded ? 190 : 110)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(CoworkPalette.panelRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(CoworkPalette.border, lineWidth: 1)
                    )

                HStack {
                    Button(instructionsExpanded ? "Compact" : "Expand") {
                        instructionsExpanded.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.muted)

                    Spacer()

                    ChromeActionButton(title: "Save", accent: false) {
                        Task { await model.updateProjectInstructions(projectID: project.id, text: projectInstructionsDraft) }
                    }
                }
            }
        }
    }

    private var scheduledPanel: some View {
        PanelCard(
            title: "Scheduled",
            isExpanded: model.isInspectorPanelExpanded(.scheduled),
            addAction: { model.showScheduleComposer(for: project.id) },
            toggleAction: { model.toggleInspectorPanel(.scheduled) }
        ) {
            let tasks = model.projectSchedules(project.id)
            if tasks.isEmpty {
                Text("No scheduled tasks for this project.")
                    .font(CoworkTypography.cardBody)
                    .foregroundStyle(CoworkPalette.muted)
            } else {
                VStack(spacing: 10) {
                    ForEach(tasks.prefix(6)) { task in
                        Button {
                            model.showScheduledTask(task.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(displayTitle(for: task.name))
                                        .font(CoworkTypography.cardTitle)
                                        .foregroundStyle(CoworkPalette.text)
                                    Spacer()
                                    statusPill(
                                        title: task.enabled ? "Active" : "Needs review",
                                        tint: task.enabled ? CoworkPalette.success : CoworkPalette.warning,
                                        icon: task.enabled ? "clock" : "exclamationmark.triangle"
                                    )
                                }
                                Text(scheduleDescription(task))
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.muted)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CoworkPalette.panelRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var contextPanel: some View {
        PanelCard(
            title: "Context",
            isExpanded: model.isInspectorPanelExpanded(.context),
            addAction: { Task { await model.attachFolder(to: project.id) } },
            toggleAction: { model.toggleInspectorPanel(.context) }
        ) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("On your computer")
                        .font(CoworkTypography.sectionTitle)
                        .foregroundStyle(CoworkPalette.text)
                    if project.bookmarks.isEmpty {
                        Text("No folder access was imported for this project.")
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.muted)
                    } else {
                        ForEach(project.bookmarks) { bookmark in
                            HStack(spacing: 12) {
                                Image(systemName: "folder")
                                    .foregroundStyle(CoworkPalette.muted)
                                Text(bookmark.displayPath.components(separatedBy: "/").last ?? bookmark.displayPath)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.text)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Memory")
                        .font(CoworkTypography.sectionTitle)
                        .foregroundStyle(CoworkPalette.text)
                    HStack(spacing: 12) {
                        Image(systemName: "waveform.path.ecg")
                            .foregroundStyle(CoworkPalette.muted)
                        Text(project.memorySummary.isEmpty ? "No project memory imported yet." : project.memorySummary)
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.muted)
                            .lineLimit(3)
                    }
                }
            }
        }
    }

    private var mcpPanel: some View {
        PanelCard(
            title: "MCP servers",
            isExpanded: model.isInspectorPanelExpanded(.mcp),
            toggleAction: { model.toggleInspectorPanel(.mcp) }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if model.codexMCPServers.isEmpty {
                    Text("No Codex MCP servers are configured yet.")
                        .font(CoworkTypography.cardBody)
                        .foregroundStyle(CoworkPalette.muted)
                }
                ForEach(model.codexMCPServers.prefix(8)) { server in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(server.name)
                                .font(CoworkTypography.cardBody)
                                .foregroundStyle(CoworkPalette.text)
                            Text(server.endpointSummary)
                                .font(CoworkTypography.cardMeta)
                                .foregroundStyle(CoworkPalette.muted)
                        }
                        Spacer()
                        statusPill(title: server.status.capitalized, tint: server.enabled ? CoworkPalette.success : CoworkPalette.warning, icon: server.enabled ? "clock" : "exclamationmark.triangle")
                    }
                }
            }
        }
    }

    private func conversationLabel(_ conversation: ConversationThread) -> String {
        if conversation.isRecoveredImport {
            return "Imported · \(conversation.title)"
        }
        if conversation.sourceScheduleID != nil {
            return "Scheduled · \(conversation.title)"
        }
        return "Conversation · \(conversation.title)"
    }

    private func linkedProcessIsRunning(_ conversation: ConversationThread) -> Bool {
        guard let linkedProcessID = conversation.linkedProcessID else {
            return false
        }
        return model.backgroundProcesses.first(where: { $0.id == linkedProcessID })?.state == .running
    }

    private func scheduleDescription(_ task: ScheduledTask) -> String {
        cadenceText(for: task)
    }

    private func selectorButton(kind: InlineSelectorKind, icon: String, text: String) -> some View {
        ControlChipButton(
            icon: icon,
            text: text,
            isActive: activeSelector == kind
        ) {
            toggleSelector(kind)
        }
    }

    @ViewBuilder
    private func inlineSelector(for kind: InlineSelectorKind) -> some View {
        switch kind {
        case .workspace:
            let bookmarkOptions = model.workspaceBookmarks(for: project).map {
                SelectorOption(
                    id: $0.id.uuidString,
                    title: $0.displayPath.components(separatedBy: "/").last ?? $0.displayPath,
                    subtitle: $0.displayPath
                )
            }
            InlineSelectorPanel(
                title: "Workspace",
                options: bookmarkOptions + [SelectorOption(id: "attach-folder", title: "Attach folder…", subtitle: "Grant this project access to another workspace folder.")],
                selectedID: model.selectedWorkspaceBookmark(for: project)?.id.uuidString
            ) { option in
                if option.id == "attach-folder" {
                    Task { await model.attachFolder(to: project.id) }
                } else if let bookmarkID = UUID(uuidString: option.id) {
                    model.selectWorkspaceBookmark(bookmarkID, for: project.id)
                }
                activeSelector = nil
            }
        case .mode:
            InlineSelectorPanel(
                title: "Mode",
                options: ComposerMode.allCases.map {
                    SelectorOption(
                        id: $0.id,
                        title: $0.rawValue,
                        subtitle: modeDescription($0)
                    )
                },
                selectedID: model.composerMode.id
            ) { option in
                if let mode = ComposerMode.allCases.first(where: { $0.id == option.id }) {
                    model.composerMode = mode
                }
                activeSelector = nil
            }
        case .model:
            InlineSelectorPanel(
                title: "Model",
                options: model.availableModels.map {
                    SelectorOption(
                        id: $0,
                        title: $0,
                        subtitle: modelSubtitle(for: $0)
                    )
                },
                selectedID: model.selectedModelName
            ) { option in
                model.selectedModelName = option.id
                activeSelector = nil
            }
        case .project:
            EmptyView()
        }
    }

    private func toggleSelector(_ kind: InlineSelectorKind) {
        activeSelector = activeSelector == kind ? nil : kind
    }

    private func modeDescription(_ mode: ComposerMode) -> String {
        switch mode {
        case .ask:
            return "Stay conversational and exploratory."
        case .agent:
            return "Emphasize autonomous execution."
        case .edit:
            return "Bias toward file edits and implementation."
        }
    }

    private func modelSubtitle(for name: String) -> String {
        switch name {
        case "Codex default":
            return "Use the model configured in the signed-in Codex account."
        case "GPT-5.4-mini":
            return "Use for lighter, lower-latency task runs."
        default:
            return "Use for higher-capability planning, research, and mixed execution."
        }
    }
}

private struct ClaudePageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(CoworkTypography.pageTitle)
                    .foregroundStyle(CoworkPalette.text)
                if let subtitle {
                    Text(subtitle)
                        .font(CoworkTypography.pageSubtitle)
                        .foregroundStyle(CoworkPalette.muted)
                        .frame(maxWidth: 840, alignment: .leading)
                }
            }
            Spacer()
            trailing
        }
    }
}

private struct SidebarSection<Content: View>: View {
    let title: String
    let isExpanded: Bool
    let toggleAction: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: toggleAction) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(CoworkTypography.sectionTitle)
                        .foregroundStyle(CoworkPalette.muted)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CoworkPalette.muted)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content
                    .transition(CoworkMotion.sectionTransition)
            }
        }
        .animation(CoworkMotion.section, value: isExpanded)
    }
}

private struct SidebarNavRow: View {
    let collapsed: Bool
    let title: String
    let icon: String
    let isSelected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(CoworkPalette.text)

                if !collapsed {
                    Text(title)
                        .font(CoworkTypography.nav)
                        .foregroundStyle(CoworkPalette.text)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(CoworkPalette.selection)
                        .matchedGeometryEffect(id: "sidebar-nav-selection", in: selectionNamespace)
                }
            }
        }
        .buttonStyle(.plain)
        .animation(CoworkMotion.selection, value: isSelected)
    }
}

private struct ScheduledTaskCard: View {
    let task: ScheduledTask

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(displayTitle(for: task.name))
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(task.sourceDescription ?? task.taskSpec.objective)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.muted)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(3)

            Spacer(minLength: 8)

            statusPill(
                title: cadenceText(for: task),
                tint: task.enabled ? CoworkPalette.success : CoworkPalette.warning,
                icon: task.enabled ? "clock" : "exclamationmark.triangle"
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
    }
}

private struct PanelCard<Content: View>: View {
    let title: String
    var isExpanded = true
    var addAction: (() -> Void)?
    var toggleAction: (() -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title)
                    .font(CoworkTypography.sectionTitle)
                    .foregroundStyle(CoworkPalette.text)
                Spacer()
                if let addAction {
                    Button(action: addAction) {
                        Image(systemName: "plus")
                            .foregroundStyle(CoworkPalette.muted)
                    }
                    .buttonStyle(.plain)
                }
                if let toggleAction {
                    Button(action: toggleAction) {
                        Image(systemName: "chevron.down")
                            .foregroundStyle(CoworkPalette.muted)
                            .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    }
                    .buttonStyle(.plain)
                }
            }
            if isExpanded {
                content
                    .transition(CoworkMotion.sectionTransition)
            }
        }
        .padding(18)
        .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
        .animation(CoworkMotion.section, value: isExpanded)
    }
}

private struct ThreadDocumentSurface: View {
    let messages: [ConversationMessage]
    let timestampStyle: Date.FormatStyle
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 22 : 28) {
            ForEach(messages) { message in
                ThreadDocumentMessage(
                    message: message,
                    timestamp: message.timestamp.formatted(timestampStyle),
                    compact: compact
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ThreadDocumentMessage: View {
    let message: ConversationMessage
    let timestamp: String
    let compact: Bool

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: compact ? 48 : 88)
                VStack(alignment: .trailing, spacing: 8) {
                    messageMeta(label: "You")
                    MarkdownMessageText(text: message.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(CoworkPalette.selection)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(CoworkPalette.border, lineWidth: 1)
                        )
                }
                .frame(maxWidth: compact ? 700 : 760, alignment: .trailing)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: compact ? 10 : 12) {
                messageMeta(label: compact ? "Assistant" : nil)
                MarkdownMessageText(text: message.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .system:
            VStack(alignment: .leading, spacing: 10) {
                messageMeta(label: "System")
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CoworkPalette.muted)
                        .padding(.top, 2)

                    MarkdownMessageText(text: message.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func messageMeta(label: String?) -> some View {
        HStack(spacing: 10) {
            if let label {
                Text(label)
                    .font(CoworkTypography.cardMeta.weight(.semibold))
                    .foregroundStyle(CoworkPalette.muted)
            }
            Text(timestamp)
                .font(CoworkTypography.cardMeta)
                .foregroundStyle(CoworkPalette.muted)
        }
    }
}

private struct MarkdownMessageText: View {
    let text: String

    var body: some View {
        Group {
            if let attributed = try? AttributedString(
                markdown: text,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .full)
            ) {
                Text(attributed)
            } else {
                Text(text)
            }
        }
        .font(CoworkTypography.cardBody)
        .foregroundStyle(CoworkPalette.text)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ThreadReplyComposer: View {
    @Binding var text: String
    let title: String
    let placeholder: String
    let actionTitle: String
    let onSend: () -> Void

    var body: some View {
        PanelCard(title: title) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(CoworkPalette.panelRaised)

                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(placeholder)
                            .font(CoworkTypography.cardBody)
                            .foregroundStyle(CoworkPalette.muted)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                    }

                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden)
                        .font(CoworkTypography.cardBody)
                        .foregroundStyle(CoworkPalette.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(minHeight: 108)
                        .background(Color.clear)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(CoworkPalette.border, lineWidth: 1)
                )

                HStack {
                    Text("Replies queue another run into this same thread.")
                        .font(CoworkTypography.cardMeta)
                        .foregroundStyle(CoworkPalette.muted)
                    Spacer()
                    ChromeActionButton(title: actionTitle, accent: true, action: onSend)
                        .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct EmptyCard: View {
    let title: String
    let summary: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)
            Text(summary)
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.muted)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
    }
}

private struct EmptyWorkspaceView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "tray")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(CoworkPalette.muted)
            Text("No project selected")
                .font(CoworkTypography.cardTitle)
                .foregroundStyle(CoworkPalette.text)
            Text("Pick a project from the sidebar to open its workspace.")
                .font(CoworkTypography.cardBody)
                .foregroundStyle(CoworkPalette.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ChromeActionButton: View {
    let title: String
    let accent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(CoworkTypography.action)
                .foregroundStyle(accent ? CoworkPalette.canvas : CoworkPalette.text)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accent ? CoworkPalette.accent : CoworkPalette.panelRaised)
                )
        }
        .buttonStyle(.plain)
    }
}

private enum InlineSelectorKind: Hashable {
    case project
    case workspace
    case mode
    case model
}

private struct SelectorOption: Identifiable, Hashable {
    let id: String
    let title: String
    var subtitle: String? = nil
}

private struct ControlChipButton: View {
    let icon: String
    let text: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(CoworkPalette.muted)

                Text(text)
                    .lineLimit(1)
                    .foregroundStyle(CoworkPalette.text)

                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(CoworkPalette.muted)
                    .rotationEffect(.degrees(isActive ? 180 : 0))
            }
            .font(CoworkTypography.cardBody)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? CoworkPalette.selection : CoworkPalette.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isActive ? CoworkPalette.text.opacity(0.22) : CoworkPalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct InlineSelectorPanel: View {
    let title: String
    let options: [SelectorOption]
    let selectedID: String?
    let onSelect: (SelectorOption) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(CoworkTypography.cardMeta.weight(.semibold))
                .foregroundStyle(CoworkPalette.muted)

            VStack(spacing: 8) {
                ForEach(options) { option in
                    Button {
                        onSelect(option)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: option.id == selectedID ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(option.id == selectedID ? CoworkPalette.text : CoworkPalette.muted.opacity(0.55))
                                .padding(.top, 2)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.title)
                                    .font(CoworkTypography.cardBody)
                                    .foregroundStyle(CoworkPalette.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let subtitle = option.subtitle {
                                    Text(subtitle)
                                        .font(CoworkTypography.cardMeta)
                                        .foregroundStyle(CoworkPalette.muted)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(option.id == selectedID ? CoworkPalette.selection : CoworkPalette.panelRaised)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(CoworkPalette.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(CoworkPalette.border, lineWidth: 1)
        )
    }
}

private struct IconChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(CoworkPalette.text)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CoworkPalette.selection.opacity(configuration.isPressed ? 1 : 0.82))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

private enum CoworkTypography {
    static let pageTitle = Font.custom("Georgia", size: 38).weight(.light)
    static let pageSubtitle = Font.system(size: 17, weight: .regular, design: .default)
    static let sectionTitle = Font.system(size: 15, weight: .medium, design: .default)
    static let nav = Font.system(size: 17, weight: .medium, design: .default)
    static let tab = Font.system(size: 17, weight: .semibold, design: .default)
    static let sidebarItem = Font.system(size: 17, weight: .regular, design: .default)
    static let sidebarMeta = Font.system(size: 13, weight: .regular, design: .default)
    static let cardTitle = Font.system(size: 19, weight: .medium, design: .default)
    static let cardBody = Font.system(size: 16, weight: .regular, design: .default)
    static let cardMeta = Font.system(size: 12, weight: .regular, design: .default)
    static let composerPlaceholder = Font.system(size: 18, weight: .regular, design: .default)
    static let composer = Font.system(size: 18, weight: .regular, design: .default)
    static let action = Font.system(size: 17, weight: .semibold, design: .default)
}

private enum CoworkPalette {
    static let canvas = Color(hex: 0x1D1B19)
    static let sidebar = Color(hex: 0x23211F)
    static let panel = Color(hex: 0x292724)
    static let panelRaised = Color(hex: 0x252320)
    static let selection = Color(hex: 0x34312E)
    static let border = Color(hex: 0x3E3B37)
    static let text = Color(hex: 0xF2ECE4)
    static let muted = Color(hex: 0xAEA59B)
    static let accent = Color(hex: 0xF4F1EC)
    static let success = Color(hex: 0x8DA950)
    static let warning = Color(hex: 0xD6A542)
    static let dot = Color(hex: 0x72A4FF)
}

@MainActor
private enum CoworkMotion {
    static let page = Animation.easeInOut(duration: 0.18)
    static let sidebar = Animation.easeInOut(duration: 0.2)
    static let section = Animation.easeInOut(duration: 0.16)
    static let selection = Animation.easeInOut(duration: 0.14)
    static let zoom = Animation.easeInOut(duration: 0.16)

    static var pageTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 10, y: 4)),
            removal: .opacity.combined(with: .scale(scale: 0.995, anchor: .center))
        )
    }

    static var sidebarBodyTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(x: -10)),
            removal: .opacity.combined(with: .offset(x: 10))
        )
    }

    static var sectionTransition: AnyTransition {
        .opacity
            .combined(with: .scale(scale: 0.985, anchor: .top))
            .combined(with: .offset(y: -4))
    }
}

private extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

private func statusPill(title: String, tint: Color, icon: String) -> some View {
    HStack(spacing: 8) {
        Image(systemName: icon)
        Text(title)
            .lineLimit(2)
    }
    .font(CoworkTypography.cardBody.weight(.medium))
    .foregroundStyle(tint)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(tint.opacity(0.14))
    )
}

private func formattedTime(hour: Int, minute: Int) -> String {
    var components = DateComponents()
    components.hour = hour
    components.minute = minute
    let formatter = DateFormatter()
    formatter.dateFormat = "h:mm a"
    return formatter.string(from: Calendar.current.date(from: components) ?? Date())
}

private func weekdayName(_ weekday: Int) -> String {
    switch weekday {
    case 1: return "Sunday"
    case 2: return "Monday"
    case 3: return "Tuesday"
    case 4: return "Wednesday"
    case 5: return "Thursday"
    case 6: return "Friday"
    case 7: return "Saturday"
    default: return "Day"
    }
}

private func displayTitle(for text: String) -> String {
    let sanitized = text
        .replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "-", with: " ")
    return sanitized.capitalized
}

private func cadenceText(for task: ScheduledTask) -> String {
    switch task.cadence.kind {
    case .daily:
        if let hour = task.cadence.hour, let minute = task.cadence.minute {
            return "Every day at ~\(formattedTime(hour: hour, minute: minute))"
        }
        return "Every day"
    case .weekly:
        if let hour = task.cadence.hour, let minute = task.cadence.minute, !task.cadence.weekdays.isEmpty {
            let days = task.cadence.weekdays.map(weekdayName).joined(separator: ", ")
            return "At \(formattedTime(hour: hour, minute: minute)), \(days)"
        }
        return "Weekly"
    case .monthly:
        if let hour = task.cadence.hour, let minute = task.cadence.minute, let day = task.cadence.monthDays.first {
            return "~At \(formattedTime(hour: hour, minute: minute)), on day \(day) of the month"
        }
        return "Monthly"
    case .once:
        if let date = task.cadence.specificDate {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return "One-time"
    case .custom:
        return task.importNotes ?? (task.cadence.customExpression ?? "Needs review")
    }
}

private func nextRunText(_ task: ScheduledTask) -> String {
    if let nextFireAt = task.nextFireAt {
        return nextFireAt.formatted(date: .abbreviated, time: .shortened)
    }
    if task.cadence.kind == .custom {
        return task.cadence.customExpression ?? "Needs review"
    }
    return "Not scheduled yet"
}

private func runStateLabel(_ state: RunState) -> String {
    switch state {
    case .queued:
        return "Queued"
    case .planning:
        return "Starting"
    case .awaitingApproval:
        return "Awaiting approval"
    case .running:
        return "Running"
    case .blocked:
        return "Blocked"
    case .succeeded:
        return "Completed"
    case .failed:
        return "Error"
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

private func runStateIcon(_ state: RunState) -> String {
    switch state {
    case .queued, .planning, .awaitingApproval, .running:
        return "clock"
    case .blocked, .failed:
        return "exclamationmark.triangle"
    case .succeeded:
        return "checkmark"
    case .canceled:
        return "nosign"
    }
}

private func runStateTint(_ state: RunState) -> Color {
    switch state {
    case .queued, .awaitingApproval:
        return CoworkPalette.muted
    case .planning, .running:
        return CoworkPalette.success
    case .blocked, .failed:
        return CoworkPalette.warning
    case .succeeded:
        return CoworkPalette.success
    case .canceled:
        return CoworkPalette.muted
    }
}

private func formattedDuration(_ interval: TimeInterval) -> String {
    if interval <= 0 {
        return "None"
    }
    let minutes = Int(interval / 60)
    if minutes < 60 {
        return "\(minutes) min"
    }
    let hours = minutes / 60
    let remainingMinutes = minutes % 60
    if remainingMinutes == 0 {
        return "\(hours) hr"
    }
    return "\(hours) hr \(remainingMinutes) min"
}
