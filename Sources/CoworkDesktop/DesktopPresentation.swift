import CoworkCore
import Foundation

enum WorkspacePage: Hashable {
    case newTask
    case projects
    case scheduled
    case scheduledTask(UUID)
    case conversation(UUID)
    case dispatch
    case customize
    case project(UUID)
}

enum ConversationRole: String, Hashable {
    case user
    case assistant
    case system
}

struct ConversationMessage: Identifiable, Hashable {
    let id: UUID
    var role: ConversationRole
    var text: String
    var timestamp: Date

    init(
        id: UUID = UUID(),
        role: ConversationRole,
        text: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
    }
}

struct ConversationThread: Identifiable, Hashable {
    let id: UUID
    var projectID: UUID
    var title: String
    var summary: String
    var isRecoveredImport: Bool
    var sourceScheduleID: UUID?
    var sourceRunID: UUID?
    var runIDs: [UUID]
    var linkedProcessID: UUID?
    var runCount: Int
    var lastActivityAt: Date
    var messages: [ConversationMessage]
}

enum BackgroundProcessState: String, Hashable {
    case queued
    case running
    case completed
    case failed

    var displayTitle: String {
        switch self {
        case .queued:
            return "Queued"
        case .running:
            return "Running"
        case .completed:
            return "Completed"
        case .failed:
            return "Failed"
        }
    }
}

struct BackgroundProcessRecord: Identifiable, Hashable {
    let id: UUID
    var projectID: UUID
    var title: String
    var detail: String
    var startedAt: Date
    var updatedAt: Date
    var state: BackgroundProcessState
    var linkedConversationID: UUID?
    var linkedRunID: UUID?
}

struct ArtifactRecord: Identifiable, Hashable {
    let id: UUID
    var runID: UUID
    var projectID: UUID
    var title: String
    var subtitle: String
    var fileURL: URL
    var updatedAt: Date
}
