// CowbellApp — a macOS menu bar app.
//
// Runs persistently in the menu bar. Listens for the distributed
// notification `com.cowbell.ring` (posted by the `cowbell` MCP server) and,
// on receipt, plays a cowbell sound, shows a system notification, bounces
// the dock icon, and records the ring in a history list shown in the menu.
//
// Architecture: the app and the MCP server are separate processes connected
// only by NSDistributedNotificationCenter. The app does not need to know
// anything about MCP; it just rings when it hears the bell.

import SwiftUI
import AVFoundation
import UserNotifications
import CowbellCore

@main
struct CowbellApp: App {
    // The single shared controller that owns the bell state.
    @StateObject private var bell = BellController()

    var body: some Scene {
        MenuBarExtra {
            BellMenu(bell: bell)
        } label: {
            // 🐮🔔 in the menu bar. Tints on activity.
            Image(systemName: bell.isRinging ? "bell.badge.fill" : "bell.fill")
        }
        .menuBarExtraStyle(.window)

        // A hidden settings scene keeps the app's lifecycle alive without
        // showing a window at launch.
        Settings {
            EmptyView()
        }
    }
}

// MARK: - Menu content

struct BellMenu: View {
    @ObservedObject var bell: BellController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Divider()

            if bell.history.isEmpty {
                Text("No rings yet — waiting for an agent to finish something. 🐮")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                Text("Recent rings")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(bell.history.prefix(8)) { event in
                    RingRow(event: event)
                }
            }

            Divider()
            controls
        }
        .padding(12)
        .frame(width: 320)
        .onAppear { bell.requestNotificationPermission() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("🔔").font(.title2)
            VStack(alignment: .leading, spacing: 1) {
                Text("Cowbell").font(.headline)
                Text(bell.statusLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                bell.testRing()
            } label: {
                Label("Test", systemImage: "bell.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var controls: some View {
        HStack {
            if !bell.history.isEmpty {
                Button("Clear") { bell.clearHistory() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

struct RingRow: View {
    let event: RingEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(event.level.emoji)
                Text(event.title).font(.caption.bold())
                Spacer()
                Text(event.timestamp.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(event.message)
                .font(.caption)
                .lineLimit(3)
            if let agent = event.agentName {
                Text("agent: \(agent)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Bell controller

@MainActor
final class BellController: ObservableObject {
    @Published private(set) var history: [RingEvent] = []
    @Published private(set) var isRinging = false
    @Published private(set) var lastRing: Date?

    private var player: AVAudioPlayer?
    private var observer: NSObjectProtocol?
    private var ringTimer: Timer?

    init() {
        loadSound()
        observeDistributedNotification()
    }

    // Note: no explicit deinit removal of the distributed-notification
    // observer. Under Swift 6 strict concurrency, @MainActor deinits are
    // nonisolated, so accessing `observer` there is unsafe. The controller
    // lives for the entire app lifetime, and the observer is released when
    // the object is deallocated, so explicit removal is unnecessary.

    var statusLine: String {
        if let lastRing {
            return "Last rung \(lastRing.formatted(.relative(presentation: .named)))"
        }
        return "Listening for rings…"
    }

    // MARK: Sound

    private func loadSound() {
        // Look for cowbell.wav in the app bundle's resources, then in the
        // development build directory next to the executable.
        let candidates: [URL] = [
            Bundle.main.url(forResource: "cowbell", withExtension: "wav"),
            developmentSoundURL,
        ].compactMap { $0 }

        for url in candidates {
            if let p = try? AVAudioPlayer(contentsOf: url) {
                p.prepareToPlay()
                self.player = p
                return
            }
        }
        // No bundled sound — SystemSoundID fallback used in ring().
        self.player = nil
    }

    /// When running from `.build/debug` without a real .app bundle, look for
    /// `Resources/cowbell.wav` relative to the executable.
    private var developmentSoundURL: URL? {
        let exec = Bundle.main.bundleURL
        // .build/<config>/CowbellApp is the exec; Resources sits at repo root.
        let repoRoot = exec.deletingLastPathComponent()   // .build/<config>/
            .deletingLastPathComponent()                  // .build/
            .deletingLastPathComponent()                  // repo root
        let candidate = repoRoot.appendingPathComponent("Resources/cowbell.wav")
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    // MARK: Distributed notifications

    private func observeDistributedNotification() {
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Cowbell.distributedNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let event = RingEvent.from(note) else { return }
            Task { @MainActor [weak self] in
                self?.handleRing(event)
            }
        }
    }

    // MARK: Ring handling

    private func handleRing(_ event: RingEvent) {
        // Record first so the menu updates immediately.
        history.insert(event, at: 0)
        if history.count > 100 { history.removeLast(history.count - 100) }
        lastRing = event.timestamp

        // Sound.
        ringSound()

        // Visual flash of the menu-bar icon for ~1.2s.
        isRinging = true
        ringTimer?.invalidate()
        ringTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.isRinging = false }
        }

        // Dock bounce to grab attention.
        NSApp.requestUserAttention(.criticalRequest)

        // System notification.
        deliverNotification(event)
    }

    private func ringSound() {
        if let player {
            player.currentTime = 0
            player.play()
        } else {
            // Fallback to a system sound if no wav is bundled.
            AudioServicesPlaySystemSound(kSystemSoundID_UserPreferredAlert)
        }
    }

    // MARK: Public actions

    func testRing() {
        let event = RingEvent(
            message: "Test ring from the menu bar. Cowbell is alive and listening!",
            title: "Cowbell Test",
            level: .info,
            agentName: "cowbell-self-test"
        )
        handleRing(event)
    }

    func clearHistory() {
        history.removeAll()
    }

    // MARK: Notifications

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func deliverNotification(_ event: RingEvent) {
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.message
        if let agent = event.agentName { content.subtitle = "from \(agent)" }
        content.sound = nil  // we already play the cowbell ourselves

        let req = UNNotificationRequest(
            identifier: event.id.uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }
}