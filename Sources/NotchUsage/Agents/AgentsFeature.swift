// SPDX-License-Identifier: MIT
import AppKit
import NotchCore
import NotchFeatures
import Observation
import SwiftUI

/// One agent session, as last seen by its hook or local session log.
public struct AgentSession: Identifiable, Hashable, Sendable {
    public enum State: String, Sendable {
        case working, waiting, done
    }

    /// "<tool>-<session id>", its file's name.
    public var id: String
    public var tool: AgentTool
    public var state: State
    /// The folder it works in, by name.
    public var project: String
    /// The provider's saved conversation title, when available.
    public var title: String?
    /// The app it runs in: a Terminal, iTerm, VS Code, and so on.
    public var app: String?
    /// The agent's process, to tell a session that ended without saying so.
    var process: pid_t?
    /// What it's waiting for, in the tool's words.
    public var detail: String?
    public var updated: Date

    /// Reads a session file: one field per line, as the hook script writes it.
    init?(id: String, contents: String, updated: Date) {
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard lines.count >= 5, let state = State(rawValue: lines[0]),
            let tool = AgentTool(rawValue: String(id.prefix { $0 != "-" }))
        else { return nil }
        func text(_ index: Int) -> String? {
            lines.indices.contains(index) && !lines[index].isEmpty ? lines[index] : nil
        }
        self.id = id
        self.tool = tool
        self.state = state
        project = text(1).map { URL(filePath: $0).lastPathComponent } ?? tool.name
        app = text(2) ?? text(3).flatMap { Self.terminals[$0] }
        process = text(4).flatMap { pid_t($0) }
        detail = text(5) ?? text(6).map { "Wants to use \($0)" }
        self.updated = updated
    }

    init(id: String, tool: AgentTool, state: State, project: String, app: String? = nil, updated: Date) {
        self.id = id
        self.tool = tool
        self.state = state
        self.project = project
        self.app = app
        self.updated = updated
    }

    /// `TERM_PROGRAM` to bundle ID, for terminals that don't pass their bundle ID on.
    private static let terminals = [
        "Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2", "vscode": "com.microsoft.VSCode",
        "WarpTerminal": "dev.warp.Warp-Stable", "ghostty": "com.mitchellh.ghostty", "WezTerm": "com.github.wez.wezterm",
    ]

    /// A session whose agent quit, or that hasn't been heard from in a day, is over.
    func isOver(at now: Date) -> Bool {
        if now.timeIntervalSince(updated) > 24 * 3600 { return true }
        guard let process, process > 1 else { return false }
        return kill(process, 0) != 0 && errno == ESRCH
    }
}

/// Something an agent did, one line of the tab's timeline. The hooks can't tell a run that failed
/// from one that finished, so there's no failed.
public struct AgentEvent: Identifiable, Hashable, Sendable {
    public enum Kind: Sendable {
        /// It took a prompt and went to work.
        case started
        /// It asked for approval.
        case asked
        case finished
    }

    public let id = UUID()
    public let kind: Kind
    /// When the hook or local session log reported it.
    public let time: Date
    /// Its session's id, "<tool>-<session id>".
    public let session: String
    public let tool: AgentTool
    public let project: String
    public let title: String?
    public let app: String?
    /// What it asked for, in the tool's words.
    public let detail: String?
    /// How long it worked, for one that finished after the tab saw it start.
    public let took: TimeInterval?

    var conversationID: String? { tool.conversationID(from: session) }

    /// What it asked for, short: "use Bash", from Claude Code's "Claude needs your permission to use
    /// Bash" or Codex's "Wants to use Bash" (as `AgentSession` reads it). Nil for any other words.
    public var request: String? {
        guard let detail else { return nil }
        for prefix in ["Claude needs your permission to ", "Wants to "] where detail.hasPrefix(prefix) {
            return String(detail.dropFirst(prefix.count))
        }
        return nil
    }
}

/// A destination Launch Services can open for an event.
struct AgentDestination: Equatable {
    let url: URL
    let label: String

    static func isCodexDesktop(_ app: String?) -> Bool {
        app == "com.openai.codex" || app == "com.openai.chat"
    }

    static func resolve(
        tool: AgentTool, session: String, app: String?,
        handlesLink: (URL) -> Bool, findApplication: (String) -> URL?
    ) -> Self? {
        if tool == .codex, isCodexDesktop(app) {
            guard let id = tool.conversationID(from: session), id != "new", id != ".", id != "..",
                let link = URL(string: "codex://threads")?.appending(path: id), handlesLink(link)
            else { return nil }
            return Self(url: link, label: "Open Codex conversation")
        }
        guard let app, let url = findApplication(app) else { return nil }
        return Self(url: url, label: "Open \(url.deletingPathExtension().lastPathComponent)")
    }
}

/// Connected tools report status through hooks. Codex also provides turn boundaries in its local
/// session logs. The closed notch announces approval requests and background completions.
@MainActor
@Observable
public final class AgentsFeature: NotchFeature {
    public let id = FeatureID.agents
    public var phase: FeaturePhase = .stopped {
        didSet { if phase != oldValue { update() } }
    }
    /// Waiting ones first, then newest first.
    public private(set) var sessions: [AgentSession] = []
    /// What the agents did, newest first: the last day, at most 50 events, in memory only.
    public private(set) var events: [AgentEvent] = []
    /// Tools with the notch's hooks in their settings.
    public private(set) var connected: Set<AgentTool> = []
    /// Why the last connect or disconnect failed.
    public private(set) var failure: String?
    /// Per-feature setting: a live activity when an agent finishes while its app is in the background.
    public var announcesDone: Bool {
        didSet { defaults.set(announcesDone, forKey: Self.announceKey) }
    }
    /// Raised when an agent finishes.
    @ObservationIgnored public var onActivity: ((Activity) -> Void)?
    /// Agents waiting for approval, for the closed notch; nil when none is.
    @ObservationIgnored public var onOngoing: ((Activity?) -> Void)?

    let hooks: AgentHooks
    private static let announceKey = "agents.announcesDone"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private let codexScanner: CodexAgentSessions
    @ObservationIgnored private var codexMonitor: Task<Void, Never>?
    @ObservationIgnored private var codexSessions: [AgentSession] = []
    @ObservationIgnored private var dismissedCodex: [String: Date] = [:]
    @ObservationIgnored private var shownWaiting: Activity?

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(hooks: AgentHooks(), defaults: defaults)
    }

    init(hooks: AgentHooks, defaults: UserDefaults) {
        self.hooks = hooks
        self.defaults = defaults
        codexScanner = CodexAgentSessions(home: hooks.codexHome)
        announcesDone = defaults.object(forKey: Self.announceKey) as? Bool ?? true
    }

    public var view: some View { AgentsView(agents: self) }

    /// Tools that are on this Mac, which can be connected.
    public var available: [AgentTool] { AgentTool.allCases.filter { hooks.isPresent($0) || connected.contains($0) } }

    /// Whether the session folder is being watched.
    var isWatching: Bool { watcher != nil }

    public func connect(_ tool: AgentTool) { change { try hooks.install(tool) } }

    public func disconnect(_ tool: AgentTool) { change { try hooks.uninstall(tool) } }

    /// Looks at the tools' settings again, which the user may have edited by hand.
    public func refreshConnected() { update() }

    /// Opens a desktop Codex conversation or brings its associated app forward.
    public func open(_ session: AgentSession) {
        if let destination = destination(tool: session.tool, session: session.id, app: session.app) {
            open(destination)
        }
    }

    /// Opens an event's destination, even once its session is over.
    public func open(_ event: AgentEvent) {
        if let destination = destination(for: event) { open(destination) }
    }

    func destination(for event: AgentEvent, currentSession: AgentSession? = nil) -> AgentDestination? {
        destination(tool: event.tool, session: event.session, app: currentSession?.app ?? event.app)
    }

    private func destination(tool: AgentTool, session: String, app: String?) -> AgentDestination? {
        let workspace = NSWorkspace.shared
        return AgentDestination.resolve(
            tool: tool, session: session, app: app,
            handlesLink: { workspace.urlForApplication(toOpen: $0) != nil },
            findApplication: { workspace.urlForApplication(withBundleIdentifier: $0) })
    }

    @discardableResult
    func open(_ destination: AgentDestination) -> Bool {
        NSWorkspace.shared.open(destination.url)
    }

    /// Whether `event` is an ask its agent is still waiting on: its session's latest write.
    public func needsYou(_ event: AgentEvent) -> Bool {
        event.kind == .asked
            && sessions.contains { $0.id == event.session && $0.state == .waiting && $0.updated == event.time }
    }

    /// Forgets a session, for one whose agent ended without saying so.
    public func clear(_ session: AgentSession) {
        if session.tool == .codex { dismissedCodex[session.id] = .now }
        try? FileManager.default.removeItem(at: hooks.states.appending(path: session.id))
        reload(announcing: false)
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        update()
    }

    /// Watches the session folder while a tool is connected and the notch runs; stopped, it lets
    /// go of everything.
    private func update() {
        connected = Set(AgentTool.allCases.filter(hooks.isInstalled))
        if !connected.isEmpty { hooks.refreshScript() }
        updateCodexMonitor()
        guard phase != .stopped, !connected.isEmpty else {
            watcher?.cancel()
            watcher = nil
            sessions = []
            events = []
            showWaiting(nil)
            return
        }
        if watcher == nil { watch() }
        reload(announcing: false)
    }

    private func updateCodexMonitor() {
        guard phase != .stopped, connected.contains(.codex) else {
            codexMonitor?.cancel()
            codexMonitor = nil
            codexSessions = []
            if !connected.contains(.codex) { dismissedCodex = [:] }
            return
        }
        guard codexMonitor == nil else { return }
        codexMonitor = Task(priority: .utility) { [weak self, codexScanner] in
            while !Task.isCancelled {
                let scanned = await codexScanner.scan()
                guard !Task.isCancelled, self != nil else { return }
                self?.applyCodexSessions(scanned)
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
    }

    private func applyCodexSessions(_ scanned: [AgentSession]) {
        codexSessions = scanned
        reload(announcing: true)
    }

    /// A new, renamed, or removed session file changes the folder; the hook script renames each
    /// file into place, so every update is one of those.
    private func watch() {
        try? FileManager.default.createDirectory(at: hooks.states, withIntermediateDirectories: true)
        let folder = Darwin.open(hooks.states.path, O_EVTONLY)
        guard folder >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload(announcing: true) }
        }
        source.setCancelHandler { close(folder) }
        source.resume()
        watcher = source
    }

    /// Reads every session again, drops the ones that are over, and tells the notch what changed.
    func reload(announcing: Bool, now: Date = .now) {
        let fileManager = FileManager.default
        let files =
            (try? fileManager.contentsOfDirectory(
                at: hooks.states, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var byID: [String: AgentSession] = [:]
        for file in files where !file.lastPathComponent.hasPrefix(".") {
            guard let contents = try? String(contentsOf: file, encoding: .utf8),
                let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                let session = AgentSession(id: file.lastPathComponent, contents: contents, updated: modified),
                connected.contains(session.tool)
            else { continue }
            if session.isOver(at: now) {
                try? fileManager.removeItem(at: file)
            } else {
                byID[session.id] = session
            }
        }
        dismissedCodex = dismissedCodex.filter { now.timeIntervalSince($0.value) < 24 * 3600 }
        for var session in codexSessions {
            if let dismissed = dismissedCodex[session.id], session.updated <= dismissed { continue }
            if var hook = byID[session.id] {
                // The hook can report approval and the originating app. Prefer it over the same
                // turn boundary, but let a later log event replace an older hook state.
                let app = AgentDestination.isCodexDesktop(session.app) ? session.app : hook.app ?? session.app
                if hook.updated >= session.updated
                    || (hook.state == session.state && session.updated.timeIntervalSince(hook.updated) < 2)
                {
                    hook.title = session.title
                    hook.app = app
                    byID[session.id] = hook
                    continue
                }
                session.app = app
            }
            byID[session.id] = session
        }
        // Waiting ones first, since those need the user; then the latest news.
        let found = byID.values.sorted {
            ($0.state == .waiting ? 1 : 0, $0.updated) > ($1.state == .waiting ? 1 : 0, $1.updated)
        }
        let before = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        sessions = found
        record(found, since: before, now: now)
        if announcing, announcesDone {
            // Only a session seen working finishes; one found already done is old news.
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            for session in found where session.state == .done {
                guard let previous = before[session.id]?.state, previous != .done, session.app != front else {
                    continue
                }
                onActivity?(
                    Activity(
                        feature: .agents, symbol: "checkmark.circle.fill", title: session.project,
                        duration: .seconds(3)))
            }
        }
        showWaiting(Self.waiting(in: found))
    }

    /// Adds each session the hook wrote since the last look to the timeline, at the time it wrote;
    /// the first look adds every session as it stands. An answered ask isn't news of its own: it just
    /// stops waiting.
    private func record(_ found: [AgentSession], since before: [String: AgentSession], now: Date) {
        for session in found.sorted(by: { $0.updated < $1.updated }) {
            let previous = before[session.id]
            guard previous?.state != session.state || previous?.updated != session.updated,
                !(previous?.state == .waiting && session.state == .working)
            else { continue }
            if session.tool == .codex, session.state != .waiting, let previous, previous.state == session.state,
                abs(session.updated.timeIntervalSince(previous.updated)) < 2
            {
                continue
            }
            let kind: AgentEvent.Kind =
                switch session.state {
                case .working: .started
                case .waiting: .asked
                case .done: .finished
                }
            // Its latest start, if the tab saw one since it last finished.
            let start = events.prefix { !($0.session == session.id && $0.kind == .finished) }
                .first { $0.session == session.id && $0.kind == .started }
            events.append(
                AgentEvent(
                    kind: kind, time: session.updated, session: session.id, tool: session.tool,
                    project: session.project, title: session.title, app: session.app,
                    detail: kind == .asked ? session.detail : nil,
                    took: kind == .finished ? start.map { session.updated.timeIntervalSince($0.time) } : nil))
        }
        let dayAgo = now.addingTimeInterval(-24 * 3600)
        events = Array(events.sorted { $0.time > $1.time }.prefix { $0.time > dayAgo }.prefix(50))
    }

    /// The closed notch's reminder that agents are waiting for approval: the project when it's one.
    static func waiting(in sessions: [AgentSession]) -> Activity? {
        let waiting = sessions.filter { $0.state == .waiting }
        guard let first = waiting.first else { return nil }
        let title = waiting.count == 1 ? first.project : "\(waiting.count) waiting"
        return Activity(feature: .agents, symbol: "hand.raised.fill", title: title, duration: .zero)
    }

    private func showWaiting(_ activity: Activity?) {
        guard activity != shownWaiting else { return }
        shownWaiting = activity
        onOngoing?(activity)
    }
}
