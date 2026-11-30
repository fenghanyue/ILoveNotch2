// SPDX-License-Identifier: MIT
import Foundation

/// Codex saves local turns even when a command hook is pending review or was installed mid-turn.
/// Only the session metadata and latest turn boundary are used for the Agents panel.
actor CodexAgentSessions {
    private struct Cached {
        let size: Int
        let modified: Date
        let session: AgentSession?
    }

    private let directory: URL
    private let titleIndex: URL
    private var cache: [String: Cached] = [:]
    private var titles: [String: String] = [:]
    private var titleIndexStamp: (size: Int, modified: Date)?
    private static let history: TimeInterval = 24 * 60 * 60
    // An incomplete rollout can be left behind by a crash. Expire it after an hour without writes.
    private static let inactivity: TimeInterval = 60 * 60
    init(home: URL) {
        directory = home.appending(path: "sessions", directoryHint: .isDirectory)
        titleIndex = home.appending(path: "session_index.jsonl")
    }

    func scan(now: Date = .now) -> [AgentSession] {
        refreshTitles()
        let files = JSONLScanning.jsonlFiles(under: directory)
        var next: [String: Cached] = [:]
        var sessions: [String: AgentSession] = [:]
        for file in files where now.timeIntervalSince(file.mtime) < Self.history {
            guard !Task.isCancelled else { return [] }
            let entry: Cached
            if let old = cache[file.path], old.size == file.size, old.modified == file.mtime {
                entry = old
            } else {
                do {
                    entry = Cached(size: file.size, modified: file.mtime, session: try Self.read(file))
                } catch {
                    continue
                }
            }
            next[file.path] = entry
            guard var session = entry.session, now.timeIntervalSince(session.updated) < Self.history,
                session.state != .working || now.timeIntervalSince(file.mtime) < Self.inactivity
            else { continue }
            if sessions[session.id].map({ $0.updated >= session.updated }) != true {
                session.title = session.tool.conversationID(from: session.id).flatMap { titles[$0] }
                sessions[session.id] = session
            }
        }
        cache = next
        return Array(sessions.values)
    }

    private struct TitleEntry: Decodable, Sendable {
        let id: String
        let name: String

        enum CodingKeys: String, CodingKey {
            case id
            case name = "thread_name"
        }
    }

    private func refreshTitles() {
        // Use a fresh URL for the stat so URL resource-value caches cannot hide an append.
        let file = URL(filePath: titleIndex.path)
        guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
            let size = values.fileSize, let modified = values.contentModificationDate
        else {
            titleIndexStamp = nil
            titles = [:]
            return
        }
        if let stamp = titleIndexStamp, stamp.size == size, stamp.modified == modified { return }
        let result = try? JSONLStreamingReader.read(path: file.path, initialState: JSONLStatelessParserState()) {
            data, _ in
            let decoder = JSONDecoder()
            return data.split(separator: UInt8(ascii: "\n")).compactMap {
                try? decoder.decode(TitleEntry.self, from: $0)
            }
        }
        guard let entries = result?.items else { return }
        var updated: [String: String] = [:]
        for entry in entries {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { updated[entry.id] = name }
        }
        titles = updated
        titleIndexStamp = (size, modified)
    }

    private static func read(_ file: JSONLScanning.DiscoveredFile) throws -> AgentSession? {
        let handle = try FileHandle(forReadingFrom: URL(filePath: file.path))
        defer { try? handle.close() }
        let newline = UInt8(ascii: "\n")
        let limit = JSONLStreamingReader.maximumRecordBytes
        guard let header = try handle.read(upToCount: limit), let line = header.split(separator: newline).first,
            let meta = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            meta["type"] as? String == "session_meta", let payload = meta["payload"] as? [String: Any],
            let id = payload["id"] as? String, AgentTool.isValidConversationID(id),
            !isSubagent(payload),
            let turn = try latestTurn(in: handle, length: UInt64(file.size))
        else { return nil }

        // A fork may contain copied turns from before the fork itself was created.
        if CodexLogUsageScanner.isChildSessionMeta(payload),
            let created = (payload["timestamp"] as? String).flatMap(OpenUsageISO8601.date(from:)),
            turn.occurred.timeIntervalSince1970 < created.timeIntervalSince1970.rounded(.down)
        {
            return nil
        }

        let project = (payload["cwd"] as? String).flatMap { $0.isEmpty ? nil : URL(filePath: $0).lastPathComponent }
        let app = payload["originator"] as? String == "Codex Desktop" ? "com.openai.codex" : nil
        return AgentSession(
            id: "codex-\(id)", tool: .codex, state: turn.state, project: project ?? AgentTool.codex.name,
            app: app, updated: turn.updated)
    }

    private static func isSubagent(_ metadata: [String: Any]) -> Bool {
        if metadata["thread_source"] as? String == "subagent" || metadata["parent_thread_id"] as? String != nil {
            return true
        }
        guard let value = (metadata["source"] as? [String: Any])?["subagent"] else { return false }
        return !(value is NSNull)
    }

    private struct Turn {
        let state: AgentSession.State
        let updated: Date
        let occurred: Date
    }

    /// Read backward to the latest boundary. Large tool responses are skipped without keeping them in memory.
    private static func latestTurn(in handle: FileHandle, length: UInt64) throws -> Turn? {
        let newline = UInt8(ascii: "\n")
        let chunk = UInt64(JSONLStreamingReader.readChunkBytes)
        var end = length
        var remainder: Data? = Data()
        while end > 0 {
            try Task.checkCancellation()
            let start = end > chunk ? end - chunk : 0
            try handle.seek(toOffset: start)
            guard let bytes = try handle.read(upToCount: Int(end - start)), !bytes.isEmpty else { return nil }
            let lines = bytes.split(separator: newline, omittingEmptySubsequences: false)
            for index in lines.indices.reversed() {
                var line = lines[index]
                if index == lines.count - 1 {
                    guard let remainder else { continue }
                    line.append(remainder)
                }
                if index == 0, start > 0 { break }
                if let turn = turn(from: line) { return turn }
            }
            if lines.count > 1 {
                remainder = lines.first
            } else if let tail = remainder, bytes.count + tail.count <= JSONLStreamingReader.maximumRecordBytes {
                remainder = bytes + tail
            } else {
                remainder = nil
            }
            end = start
        }
        return nil
    }

    private static let boundaryMarkers = [
        "task_started", "turn_started", "task_complete", "turn_complete", "turn_aborted",
    ]
    .map { Data("\"\($0)\"".utf8) }

    private static func turn(from line: Data) -> Turn? {
        guard boundaryMarkers.contains(where: { line.range(of: $0) != nil }),
            let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            object["type"] as? String == "event_msg", let payload = object["payload"] as? [String: Any],
            let type = payload["type"] as? String, let timestamp = object["timestamp"] as? String,
            let date = OpenUsageISO8601.date(from: timestamp)
        else { return nil }
        let state: AgentSession.State
        switch type {
        case "task_started", "turn_started": state = .working
        case "task_complete", "turn_complete", "turn_aborted": state = .done
        default: return nil
        }
        let occurred =
            (payload[state == .working ? "started_at" : "completed_at"] as? NSNumber)
            .map { Date(timeIntervalSince1970: $0.doubleValue) } ?? date
        return Turn(state: state, updated: date, occurred: occurred)
    }
}
