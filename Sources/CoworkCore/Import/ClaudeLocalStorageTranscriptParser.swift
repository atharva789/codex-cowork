import Foundation

public enum ClaudeRecoveredMessageRole: String, Sendable, Equatable {
    case user
    case assistant
    case system
}

public struct ClaudeRecoveredMessage: Sendable, Equatable {
    public var role: ClaudeRecoveredMessageRole
    public var text: String
    public var timestamp: Date
    public var sourcePath: String

    public init(role: ClaudeRecoveredMessageRole, text: String, timestamp: Date, sourcePath: String) {
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.sourcePath = sourcePath
    }
}

public struct ClaudeRecoveredSession: Sendable, Equatable {
    public var sessionID: String
    public var title: String
    public var summary: String
    public var createdAt: Date
    public var lastActivityAt: Date
    public var sourcePath: String
    public var messages: [ClaudeRecoveredMessage]

    public init(
        sessionID: String,
        title: String,
        summary: String,
        createdAt: Date,
        lastActivityAt: Date,
        sourcePath: String,
        messages: [ClaudeRecoveredMessage]
    ) {
        self.sessionID = sessionID
        self.title = title
        self.summary = summary
        self.createdAt = createdAt
        self.lastActivityAt = lastActivityAt
        self.sourcePath = sourcePath
        self.messages = messages
    }
}

public struct ClaudeRecoveredConversationArchive: Sendable, Equatable {
    public var scheduleMessages: [UUID: [ClaudeRecoveredMessage]]
    public var projectMessages: [UUID: [ClaudeRecoveredMessage]]
    public var scheduleSessions: [UUID: [ClaudeRecoveredSession]]

    public init(
        scheduleMessages: [UUID: [ClaudeRecoveredMessage]] = [:],
        projectMessages: [UUID: [ClaudeRecoveredMessage]] = [:],
        scheduleSessions: [UUID: [ClaudeRecoveredSession]] = [:]
    ) {
        self.scheduleMessages = scheduleMessages
        self.projectMessages = projectMessages
        self.scheduleSessions = scheduleSessions
    }

    public static let empty = ClaudeRecoveredConversationArchive()
}

public struct ClaudeLocalStorageTranscriptParser: Sendable {
    public var paths: ClaudeCoworkImportPaths

    public init(paths: ClaudeCoworkImportPaths = .default()) {
        self.paths = paths
    }

    public func collect(
        projects: [Project],
        scheduledTasks: [ScheduledTask]
    ) throws -> ClaudeRecoveredConversationArchive {
        let targets = buildTargets(projects: projects, scheduledTasks: scheduledTasks)
        guard targets.isEmpty == false else {
            return .empty
        }

        let scheduleProjectIDs = Dictionary(uniqueKeysWithValues: scheduledTasks.map { ($0.id, $0.taskSpec.projectID) })
        var archive = collectStructuredSessions(targets: targets, scheduleProjectIDs: scheduleProjectIDs)

        let files = candidateFiles()
        guard files.isEmpty == false else {
            return archive
        }

        var scheduleMessages: [UUID: [ScoredFragment]] = [:]
        var projectMessages: [UUID: [ScoredFragment]] = [:]

        for fileURL in files {
            let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
            let modificationDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let fragments = extractCandidateStrings(from: data)

            for fragment in fragments {
                let normalizedFragment = normalize(fragment)
                guard normalizedFragment.isEmpty == false else {
                    continue
                }

                for target in targets {
                    let score = matchScore(fragment: normalizedFragment, target: target)
                    guard score > 0 else {
                        continue
                    }

                    let scored = ScoredFragment(
                        message: ClaudeRecoveredMessage(
                            role: classifyRole(for: fragment),
                            text: fragment,
                            timestamp: modificationDate,
                            sourcePath: fileURL.path
                        ),
                        score: score
                    )

                    switch target.kind {
                    case let .schedule(id):
                        scheduleMessages[id, default: []].append(scored)
                    case let .project(id):
                        projectMessages[id, default: []].append(scored)
                    }
                }
            }
        }

        mergeMessages(into: &archive.scheduleMessages, from: finalize(scheduleMessages))
        mergeMessages(into: &archive.projectMessages, from: finalize(projectMessages))
        return archive
    }
}

private extension ClaudeLocalStorageTranscriptParser {
    enum TargetKind: Hashable {
        case schedule(UUID)
        case project(UUID)
    }

    struct TranscriptTarget: Hashable {
        var kind: TargetKind
        var aliases: [String]
        var keywords: [String]
    }

    struct ScoredFragment {
        var message: ClaudeRecoveredMessage
        var score: Int
    }

    struct StructuredSessionMetadata {
        var sessionID: String
        var title: String
        var processName: String?
        var scheduledTaskIdentifier: String?
        var initialMessage: String?
        var createdAt: Date
        var lastActivityAt: Date
        var sourcePath: String
    }

    struct StructuredCollection {
        var scheduleMessages: [UUID: [ClaudeRecoveredMessage]] = [:]
        var projectMessages: [UUID: [ClaudeRecoveredMessage]] = [:]
        var scheduleSessions: [UUID: [ClaudeRecoveredSession]] = [:]
    }

    func mergeMessages(
        into destination: inout [UUID: [ClaudeRecoveredMessage]],
        from source: [UUID: [ClaudeRecoveredMessage]]
    ) {
        for (id, messages) in source {
            var seen = Set(destination[id, default: []].map { normalize($0.text) + "|\($0.timestamp.timeIntervalSince1970)" })
            for message in messages {
                let key = normalize(message.text) + "|\(message.timestamp.timeIntervalSince1970)"
                guard seen.insert(key).inserted else {
                    continue
                }
                destination[id, default: []].append(message)
            }
            destination[id]?.sort { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.text.localizedCaseInsensitiveCompare(rhs.text) == .orderedAscending
            }
        }
    }

    func collectStructuredSessions(
        targets: [TranscriptTarget],
        scheduleProjectIDs: [UUID: UUID]
    ) -> ClaudeRecoveredConversationArchive {
        var collected = StructuredCollection()

        for fileURL in structuredSessionFiles() {
            guard let metadata = parseStructuredSessionMetadata(fileURL) else {
                continue
            }

            guard let scheduleID = matchedScheduleID(for: metadata, targets: targets) else {
                continue
            }

            let messages = parseStructuredAuditMessages(for: metadata)
            guard messages.isEmpty == false else {
                continue
            }

            let sessionTitle = normalizedStructuredSessionTitle(metadata)
            let summary = messages.last(where: { $0.role == .assistant })?.text
                ?? messages.last?.text
                ?? sessionTitle
            let session = ClaudeRecoveredSession(
                sessionID: metadata.sessionID,
                title: sessionTitle,
                summary: summary,
                createdAt: metadata.createdAt,
                lastActivityAt: metadata.lastActivityAt,
                sourcePath: metadata.sourcePath,
                messages: messages
            )

            collected.scheduleSessions[scheduleID, default: []].append(session)
            collected.scheduleMessages[scheduleID, default: []].append(contentsOf: messages)
            if let projectID = scheduleProjectIDs[scheduleID] {
                collected.projectMessages[projectID, default: []].append(contentsOf: messages)
            }
        }

        for scheduleID in collected.scheduleSessions.keys {
            collected.scheduleSessions[scheduleID]?.sort { lhs, rhs in
                if lhs.lastActivityAt != rhs.lastActivityAt {
                    return lhs.lastActivityAt > rhs.lastActivityAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            if let sessions = collected.scheduleSessions[scheduleID], sessions.count > 12 {
                collected.scheduleSessions[scheduleID] = Array(sessions.prefix(12))
            }
        }

        return ClaudeRecoveredConversationArchive(
            scheduleMessages: collected.scheduleMessages.mapValues(deduplicateRecoveredMessages),
            projectMessages: collected.projectMessages.mapValues(deduplicateRecoveredMessages),
            scheduleSessions: collected.scheduleSessions
        )
    }

    func structuredSessionFiles() -> [URL] {
        let root = paths.claudeSupportRoot.appendingPathComponent("local-agent-mode-sessions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.path) else {
            return []
        }

        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        var files: [URL] = []
        while let fileURL = enumerator?.nextObject() as? URL {
            guard fileURL.pathExtension == "json" else {
                continue
            }
            guard fileURL.lastPathComponent.hasPrefix("local_") else {
                continue
            }
            guard fileURL.path.contains("/skills-plugin/") == false else {
                continue
            }
            files.append(fileURL)
        }

        return files.sorted {
            let lhsDate = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhsDate > rhsDate
        }
    }

    func parseStructuredSessionMetadata(_ fileURL: URL) -> StructuredSessionMetadata? {
        guard
            let data = try? Data(contentsOf: fileURL),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        guard let sessionID = object["sessionId"] as? String else {
            return nil
        }

        let title = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let processName = (object["processName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let createdAt = dateFromMilliseconds(object["createdAt"]) ?? Date()
        let lastActivityAt = dateFromMilliseconds(object["lastActivityAt"]) ?? createdAt

        return StructuredSessionMetadata(
            sessionID: sessionID,
            title: title?.isEmpty == false ? title! : displayTitle(sessionID),
            processName: processName,
            scheduledTaskIdentifier: object["scheduledTaskId"] as? String,
            initialMessage: object["initialMessage"] as? String,
            createdAt: createdAt,
            lastActivityAt: lastActivityAt,
            sourcePath: fileURL.path
        )
    }

    func parseStructuredAuditMessages(for metadata: StructuredSessionMetadata) -> [ClaudeRecoveredMessage] {
        let auditURL = URL(fileURLWithPath: metadata.sourcePath)
            .deletingPathExtension()
            .appendingPathComponent("audit.jsonl")
        guard let contents = try? String(contentsOf: auditURL, encoding: .utf8) else {
            if let fallback = structuredPromptPreview(from: metadata.initialMessage), fallback.isEmpty == false {
                return [
                    ClaudeRecoveredMessage(
                        role: .user,
                        text: fallback,
                        timestamp: metadata.createdAt,
                        sourcePath: auditURL.path
                    )
                ]
            }
            return []
        }

        var messages: [ClaudeRecoveredMessage] = []
        for rawLine in contents.split(separator: "\n", omittingEmptySubsequences: true) {
            guard
                let data = rawLine.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                continue
            }

            let timestamp = auditTimestamp(from: object) ?? metadata.lastActivityAt
            let sourcePath = auditURL.path

            switch object["type"] as? String {
            case "user":
                messages.append(contentsOf: recoveredUserMessages(from: object, timestamp: timestamp, sourcePath: sourcePath))
            case "assistant":
                messages.append(contentsOf: recoveredAssistantMessages(from: object, timestamp: timestamp, sourcePath: sourcePath))
            default:
                continue
            }
        }

        if messages.isEmpty, let fallback = structuredPromptPreview(from: metadata.initialMessage), fallback.isEmpty == false {
            messages.append(
                ClaudeRecoveredMessage(
                    role: .user,
                    text: fallback,
                    timestamp: metadata.createdAt,
                    sourcePath: auditURL.path
                )
            )
        }

        return deduplicateRecoveredMessages(messages)
    }

    func recoveredUserMessages(
        from object: [String: Any],
        timestamp: Date,
        sourcePath: String
    ) -> [ClaudeRecoveredMessage] {
        guard let message = object["message"] as? [String: Any] else {
            return []
        }
        guard let content = message["content"] else {
            return []
        }

        if let text = content as? String,
           let preview = structuredPromptPreview(from: text),
           preview.isEmpty == false {
            return [
                ClaudeRecoveredMessage(
                    role: .user,
                    text: preview,
                    timestamp: timestamp,
                    sourcePath: sourcePath
                )
            ]
        }

        return []
    }

    func recoveredAssistantMessages(
        from object: [String: Any],
        timestamp: Date,
        sourcePath: String
    ) -> [ClaudeRecoveredMessage] {
        guard
            let message = object["message"] as? [String: Any],
            let content = message["content"] as? [[String: Any]]
        else {
            return []
        }

        var messages: [ClaudeRecoveredMessage] = []
        for block in content {
            switch block["type"] as? String {
            case "text":
                if let text = (block["text"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   text.isEmpty == false {
                    messages.append(
                        ClaudeRecoveredMessage(
                            role: .assistant,
                            text: text,
                            timestamp: timestamp,
                            sourcePath: sourcePath
                        )
                    )
                }
            case "tool_use":
                if let summary = humanizedToolUse(from: block) {
                    messages.append(
                        ClaudeRecoveredMessage(
                            role: .system,
                            text: summary,
                            timestamp: timestamp,
                            sourcePath: sourcePath
                        )
                    )
                }
            default:
                continue
            }
        }

        return messages
    }

    func humanizedToolUse(from block: [String: Any]) -> String? {
        guard let name = block["name"] as? String, name.isEmpty == false else {
            return nil
        }

        if name == "ToolSearch" {
            return "Loaded available tools."
        }

        if name.hasPrefix("mcp__") {
            let pieces = name.components(separatedBy: "__")
            guard pieces.count >= 3 else {
                return "Used an MCP integration."
            }

            let server = pieces[1]
            let tool = pieces[2]
            if server.contains("-") || server.range(of: #"[A-Za-z]"#, options: .regularExpression) != nil {
                return "Used \(displayTitle(server)) integration · \(displayTitle(tool))."
            }
            return "Called \(displayTitle(tool))."
        }

        return "Called \(displayTitle(name))."
    }

    func matchedScheduleID(for metadata: StructuredSessionMetadata, targets: [TranscriptTarget]) -> UUID? {
        if let scheduledTaskIdentifier = metadata.scheduledTaskIdentifier {
            let normalizedIdentifier = normalize(scheduledTaskIdentifier)
            if let exactMatch = targets.first(where: { target in
                guard case let .schedule(scheduleID) = target.kind else {
                    return false
                }
                _ = scheduleID
                return target.aliases.contains(where: { normalize($0) == normalizedIdentifier })
            }) {
                if case let .schedule(scheduleID) = exactMatch.kind {
                    return scheduleID
                }
            }
        }

        let signal = normalize([
            metadata.title,
            metadata.processName,
            metadata.initialMessage,
            metadata.scheduledTaskIdentifier,
        ]
        .compactMap { $0 }
        .joined(separator: "\n"))

        guard signal.isEmpty == false else {
            return nil
        }

        let ranked = targets.compactMap { target -> (UUID, Int)? in
            guard case let .schedule(scheduleID) = target.kind else {
                return nil
            }
            let score = matchScore(fragment: signal, target: target)
            guard score > 0 else {
                return nil
            }
            return (scheduleID, score)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 {
                return lhs.1 > rhs.1
            }
            return lhs.0.uuidString < rhs.0.uuidString
        }

        return ranked.first?.0
    }

    func structuredPromptPreview(from text: String?) -> String? {
        guard let text else {
            return nil
        }

        let cleaned = cleanExtractedString(text)
        guard cleaned.isEmpty == false else {
            return nil
        }

        if cleaned.contains("<scheduled-task") {
            let lines = cleaned
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { line in
                    line.isEmpty == false
                        && line.hasPrefix("<scheduled-task") == false
                        && line.hasPrefix("This is an automated run of a scheduled task.") == false
                        && line.hasPrefix("##") == false
                        && line.hasPrefix("- ") == false
                }

            if let youAreLine = lines.first(where: { $0.hasPrefix("You are ") }) {
                return youAreLine
            }
            return lines.prefix(3).joined(separator: "\n")
        }

        return cleaned
    }

    func normalizedStructuredSessionTitle(_ metadata: StructuredSessionMetadata) -> String {
        if let scheduledTaskIdentifier = metadata.scheduledTaskIdentifier, scheduledTaskIdentifier.isEmpty == false {
            return displayTitle(scheduledTaskIdentifier)
        }
        if metadata.title.isEmpty == false {
            return metadata.title
        }
        if let processName = metadata.processName, processName.isEmpty == false {
            return displayTitle(processName)
        }
        return displayTitle(metadata.sessionID)
    }

    func auditTimestamp(from object: [String: Any]) -> Date? {
        if let raw = object["_audit_timestamp"] as? String {
            if let date = fullISO8601Formatter.date(from: raw) {
                return date
            }
            return ISO8601DateFormatter().date(from: raw)
        }
        return nil
    }

    func dateFromMilliseconds(_ value: Any?) -> Date? {
        switch value {
        case let number as NSNumber:
            return Date(timeIntervalSince1970: number.doubleValue / 1000)
        case let string as String:
            guard let milliseconds = Double(string) else {
                return nil
            }
            return Date(timeIntervalSince1970: milliseconds / 1000)
        default:
            return nil
        }
    }

    func deduplicateRecoveredMessages(_ messages: [ClaudeRecoveredMessage]) -> [ClaudeRecoveredMessage] {
        var seen: Set<String> = []
        var result: [ClaudeRecoveredMessage] = []

        for message in messages.sorted(by: recoveredMessageSort) {
            let key = normalize(message.text) + "|\(message.role.rawValue)|\(message.timestamp.timeIntervalSince1970)"
            guard seen.insert(key).inserted else {
                continue
            }
            result.append(message)
        }

        return result.sorted(by: recoveredMessageSort)
    }

    func recoveredMessageSort(lhs: ClaudeRecoveredMessage, rhs: ClaudeRecoveredMessage) -> Bool {
        if lhs.timestamp != rhs.timestamp {
            return lhs.timestamp < rhs.timestamp
        }
        return lhs.text.localizedCaseInsensitiveCompare(rhs.text) == .orderedAscending
    }

    func candidateFiles() -> [URL] {
        let fileManager = FileManager.default
        let indexedDBBlobRoot = paths.claudeSupportRoot
            .appendingPathComponent("IndexedDB/https_claude.ai_0.indexeddb.blob", isDirectory: true)
        let indexedDBLevelDBRoot = paths.claudeSupportRoot
            .appendingPathComponent("IndexedDB/https_claude.ai_0.indexeddb.leveldb", isDirectory: true)
        let sessionStorageRoot = paths.claudeSupportRoot
            .appendingPathComponent("Session Storage", isDirectory: true)

        let roots = [indexedDBBlobRoot, indexedDBLevelDBRoot, sessionStorageRoot]

        var files: [URL] = []
        for root in roots where fileManager.fileExists(atPath: root.path) {
            let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )

            while let fileURL = enumerator?.nextObject() as? URL {
                guard
                    let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                    values.isRegularFile == true
                else {
                    continue
                }

                let fileSize = values.fileSize ?? 0
                guard fileSize > 0, fileSize <= 5_000_000 else {
                    continue
                }
                files.append(fileURL)
            }
        }

        return files.sorted {
            let lhsDate = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhsDate > rhsDate
        }
    }

    func buildTargets(projects: [Project], scheduledTasks: [ScheduledTask]) -> [TranscriptTarget] {
        var targets: [TranscriptTarget] = []

        for project in projects {
            let aliases = uniqueAliases([
                project.name,
                project.origin?.identifier,
                project.origin?.reference.flatMap { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent },
                project.memorySummary,
            ].compactMap { $0 })

            targets.append(
                TranscriptTarget(
                    kind: .project(project.id),
                    aliases: aliases,
                    keywords: keywords(from: [project.name, project.instructions, project.memorySummary])
                )
            )
        }

        for task in scheduledTasks {
            let aliases = uniqueAliases([
                task.name,
                displayTitle(task.name),
                task.origin?.identifier,
                task.origin?.reference.flatMap { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent },
                task.sourceDescription,
            ].compactMap { $0 })

            targets.append(
                TranscriptTarget(
                    kind: .schedule(task.id),
                    aliases: aliases,
                    keywords: keywords(from: [
                        task.name,
                        task.sourceDescription ?? "",
                        task.taskSpec.objective,
                    ])
                )
            )
        }

        return targets
    }

    func extractCandidateStrings(from data: Data) -> [String] {
        let ascii = extractPrintableRuns(from: data, minLength: 18)
        let utf16 = extractUTF16LERuns(from: data, minLength: 18)
        let merged = ascii + utf16

        var unique: Set<String> = []
        var results: [String] = []

        for item in merged {
            let cleaned = cleanExtractedString(item)
            guard isInteresting(cleaned) else {
                continue
            }
            if unique.insert(cleaned).inserted {
                results.append(cleaned)
            }
        }

        return results
    }

    func extractPrintableRuns(from data: Data, minLength: Int) -> [String] {
        var current: [UInt8] = []
        var strings: [String] = []

        func flush() {
            guard current.count >= minLength, let string = String(bytes: current, encoding: .utf8) else {
                current.removeAll(keepingCapacity: true)
                return
            }
            strings.append(string)
            current.removeAll(keepingCapacity: true)
        }

        for byte in data {
            if isPrintable(byte) {
                current.append(byte)
            } else {
                flush()
            }
        }
        flush()
        return strings
    }

    func extractUTF16LERuns(from data: Data, minLength: Int) -> [String] {
        var currentScalars: [UInt16] = []
        var strings: [String] = []
        var index = 0
        let bytes = Array(data)

        func flush() {
            guard currentScalars.count >= minLength else {
                currentScalars.removeAll(keepingCapacity: true)
                return
            }
            let scalarBytes = currentScalars.flatMap { value in
                [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
            }
            if let string = String(data: Data(scalarBytes), encoding: .utf16LittleEndian) {
                strings.append(string)
            }
            currentScalars.removeAll(keepingCapacity: true)
        }

        while index + 1 < bytes.count {
            let value = UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8)
            if isPrintable(value) {
                currentScalars.append(value)
            } else {
                flush()
            }
            index += 2
        }
        flush()
        return strings
    }

    func cleanExtractedString(_ string: String) -> String {
        let replaced = string
            .replacingOccurrences(of: "\0", with: " ")
            .replacingOccurrences(of: "\r", with: "\n")
        let collapsedLines = replaced
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                line.replacingOccurrences(of: #"[\t ]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { $0.isEmpty == false }
        return collapsedLines.joined(separator: "\n")
    }

    func isInteresting(_ string: String) -> Bool {
        guard string.count >= 24 else {
            return false
        }
        let lowered = string.lowercased()
        let blockedTerms = [
            "anthropic pbc",
            "copyright",
            "sdk",
            "claude api",
            "model migration",
            "system prompt guidance",
            "managed agents",
        ]
        if blockedTerms.contains(where: lowered.contains) {
            return false
        }

        let letterCount = string.unicodeScalars.filter(CharacterSet.letters.contains).count
        let slashCount = string.filter { $0 == "/" }.count
        if letterCount < 12 || slashCount > max(8, string.count / 12) {
            return false
        }

        return true
    }

    func matchScore(fragment: String, target: TranscriptTarget) -> Int {
        var score = 0

        for alias in target.aliases {
            let normalizedAlias = normalize(alias)
            guard normalizedAlias.isEmpty == false else {
                continue
            }
            if fragment.contains(normalizedAlias) {
                score += max(6, min(18, normalizedAlias.count))
            }
        }

        let keywordMatches = target.keywords.filter { fragment.contains($0) }
        score += keywordMatches.count * 2

        return score
    }

    func finalize(_ scoredMessages: [UUID: [ScoredFragment]]) -> [UUID: [ClaudeRecoveredMessage]] {
        var result: [UUID: [ClaudeRecoveredMessage]] = [:]

        for (id, fragments) in scoredMessages {
            let ranked = fragments.sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.message.timestamp != rhs.message.timestamp {
                    return lhs.message.timestamp < rhs.message.timestamp
                }
                return lhs.message.text.count > rhs.message.text.count
            }

            var messages: [ClaudeRecoveredMessage] = []
            var seenNormalized: Set<String> = []

            for fragment in ranked {
                let normalized = normalize(fragment.message.text)
                guard seenNormalized.insert(normalized).inserted else {
                    continue
                }
                messages.append(fragment.message)
                if messages.count == 18 {
                    break
                }
            }

            result[id] = messages.sorted { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.text.localizedCaseInsensitiveCompare(rhs.text) == .orderedAscending
            }
        }

        return result
    }

    func uniqueAliases(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.compactMap { value in
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.isEmpty == false else {
                return nil
            }
            let normalized = normalize(cleaned)
            guard normalized.isEmpty == false, seen.insert(normalized).inserted else {
                return nil
            }
            return cleaned
        }
    }

    func keywords(from values: [String]) -> [String] {
        let stopWords: Set<String> = [
            "about", "after", "again", "also", "because", "claude", "cowork", "daily", "email",
            "every", "from", "into", "local", "project", "reply", "research", "scheduled", "task",
            "that", "their", "there", "these", "this", "with", "when", "your",
        ]

        let tokens = values
            .joined(separator: " ")
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count >= 5 && !stopWords.contains($0) }

        var seen: Set<String> = []
        return tokens.filter { seen.insert($0).inserted }
    }

    func normalize(_ string: String) -> String {
        string
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func classifyRole(for string: String) -> ClaudeRecoveredMessageRole {
        let lowered = string.lowercased()
        if lowered.hasPrefix("project:")
            || lowered.contains("scheduled task")
            || lowered.contains("tool_use")
            || lowered.contains("tool_result")
            || lowered.contains("created artifact")
            || lowered.contains("cadence:")
            || lowered.contains("/home/claude/")
            || lowered.contains("used ")
            || lowered.contains("loaded tools")
        {
            return .system
        }

        if lowered.hasPrefix("i’ll ")
            || lowered.hasPrefix("i'll ")
            || lowered.contains("run complete")
            || lowered.contains("here's what happened")
            || lowered.contains("sending ")
            || lowered.contains("summary before acting")
        {
            return .assistant
        }

        return .assistant
    }

    func isPrintable(_ byte: UInt8) -> Bool {
        byte == 9 || byte == 10 || byte == 13 || (32...126).contains(byte)
    }

    func isPrintable(_ scalar: UInt16) -> Bool {
        scalar == 9 || scalar == 10 || scalar == 13 || (32...126).contains(scalar)
    }

    func displayTitle(_ value: String) -> String {
        value
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { component in
                component.prefix(1).uppercased() + component.dropFirst()
            }
            .joined(separator: " ")
    }

    var fullISO8601Formatter: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}
