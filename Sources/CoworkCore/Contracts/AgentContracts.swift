import Foundation

public struct FileReadRequest: Codable, Sendable, Equatable {
    public var path: String
    public var lineOffset: Int?
    public var lineLimit: Int?

    public init(path: String, lineOffset: Int? = nil, lineLimit: Int? = nil) {
        self.path = path
        self.lineOffset = lineOffset
        self.lineLimit = lineLimit
    }
}

public struct FileWriteRequest: Codable, Sendable, Equatable {
    public var path: String
    public var contents: String
    public var createIntermediates: Bool

    public init(path: String, contents: String, createIntermediates: Bool = false) {
        self.path = path
        self.contents = contents
        self.createIntermediates = createIntermediates
    }
}

public struct FileEditRequest: Codable, Sendable, Equatable {
    public var path: String
    public var original: String
    public var replacement: String
    public var replaceAll: Bool

    public init(path: String, original: String, replacement: String, replaceAll: Bool = false) {
        self.path = path
        self.original = original
        self.replacement = replacement
        self.replaceAll = replaceAll
    }
}

public struct FileSearchRequest: Codable, Sendable, Equatable {
    public var pattern: String
    public var rootPath: String
    public var glob: String?

    public init(pattern: String, rootPath: String, glob: String? = nil) {
        self.pattern = pattern
        self.rootPath = rootPath
        self.glob = glob
    }
}

public struct ShellExecutionRequest: Codable, Sendable, Equatable {
    public var command: String
    public var workingDirectory: String
    public var environment: [String: String]
    public var timeout: TimeInterval?

    public init(
        command: String,
        workingDirectory: String,
        environment: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) {
        self.command = command
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.timeout = timeout
    }
}

public struct ShellExecutionResult: Codable, Sendable, Equatable {
    public var stdout: String
    public var stderr: String
    public var exitCode: Int32
    public var duration: TimeInterval

    public init(stdout: String, stderr: String, exitCode: Int32, duration: TimeInterval) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
        self.duration = duration
    }
}

public struct GitOperationRequest: Codable, Sendable, Equatable {
    public enum Operation: String, Codable, Sendable, CaseIterable {
        case status
        case diff
        case commit
        case checkout
        case branch
    }

    public var operation: Operation
    public var workingDirectory: String
    public var arguments: [String]

    public init(operation: Operation, workingDirectory: String, arguments: [String] = []) {
        self.operation = operation
        self.workingDirectory = workingDirectory
        self.arguments = arguments
    }
}

public struct BrowserDOMRequest: Codable, Sendable, Equatable {
    public enum Operation: String, Codable, Sendable, CaseIterable {
        case navigate
        case click
        case fill
        case evaluate
        case snapshot
    }

    public var sessionID: UUID
    public var operation: Operation
    public var target: String
    public var payload: String?

    public init(sessionID: UUID, operation: Operation, target: String, payload: String? = nil) {
        self.sessionID = sessionID
        self.operation = operation
        self.target = target
        self.payload = payload
    }
}

public struct ScreenshotArtifact: Codable, Sendable, Equatable {
    public var path: String
    public var createdAt: Date

    public init(path: String, createdAt: Date = Date()) {
        self.path = path
        self.createdAt = createdAt
    }
}

public protocol ToolHarness: Sendable {
    func readFile(_ request: FileReadRequest) async throws -> String
    func writeFile(_ request: FileWriteRequest) async throws
    func editFile(_ request: FileEditRequest) async throws
    func searchFiles(_ request: FileSearchRequest) async throws -> [String]
    func executeShell(_ request: ShellExecutionRequest) async throws -> ShellExecutionResult
    func performGitOperation(_ request: GitOperationRequest) async throws -> String
    func performBrowserDOMOperation(_ request: BrowserDOMRequest) async throws -> String
    func performComputerAction(_ action: ComputerAction) async throws -> String
    func captureScreenshot() async throws -> ScreenshotArtifact
    func performOCR(on artifact: ScreenshotArtifact) async throws -> String
    func exportArtifact(at path: String, for runID: UUID) async throws -> URL
}

public struct AgentServiceRequest: Codable, Sendable, Equatable {
    public enum Operation: String, Codable, Sendable, CaseIterable {
        case startRun = "start_run"
        case resumeRun = "resume_run"
        case cancelRun = "cancel_run"
        case evaluatePermissions = "evaluate_permissions"
    }

    public var operation: Operation
    public var projectID: UUID
    public var runID: UUID?
    public var taskSpec: TaskSpec?

    public init(operation: Operation, projectID: UUID, runID: UUID? = nil, taskSpec: TaskSpec? = nil) {
        self.operation = operation
        self.projectID = projectID
        self.runID = runID
        self.taskSpec = taskSpec
    }
}

public struct AgentServiceReply: Codable, Sendable, Equatable {
    public var accepted: Bool
    public var message: String
    public var runID: UUID?

    public init(accepted: Bool, message: String, runID: UUID? = nil) {
        self.accepted = accepted
        self.message = message
        self.runID = runID
    }
}

public struct PowerHelperCommand: Codable, Sendable, Equatable {
    public enum Operation: String, Codable, Sendable, CaseIterable {
        case scheduleWake = "schedule_wake"
        case acquireAssertion = "acquire_assertion"
        case releaseAssertion = "release_assertion"
    }

    public var operation: Operation
    public var fireDate: Date?
    public var reason: String

    public init(operation: Operation, fireDate: Date? = nil, reason: String) {
        self.operation = operation
        self.fireDate = fireDate
        self.reason = reason
    }
}
