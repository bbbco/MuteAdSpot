import AppKit
import ServiceManagement

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/MuteAdSpot.log")

/// Appends a timestamped line to ~/Library/Logs/MuteAdSpot.log.
func appLog(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    NSLog("%@", message)
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        handle.seekToEndOfFile()
        handle.write(data)
        try? handle.close()
    } else {
        try? data.write(to: logURL)
    }
}

struct SpotifySnapshot {
    enum PlayerState: String { case playing, paused, stopped }
    let state: PlayerState
    let url: String
    let volume: Int
    let title: String
    let artist: String

    var isAd: Bool { url.contains(":ad:") }
}

enum Spotify {
    static let bundleID = "com.spotify.client"

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    enum Failure: Error { case notPermitted, failed(Int) }
    private static var lastError: String?

    /// Reads the player. The first call triggers macOS's one-time Automation consent prompt.
    static func snapshot() -> Result<SpotifySnapshot, Failure> {
        // Compare against Spotify's enum constants: `as text` yields raw codes outside Script Editor.
        let source = """
        with timeout of 3 seconds
            tell application id "\(bundleID)"
                if player state is playing then
                    set stateName to "playing"
                else if player state is paused then
                    set stateName to "paused"
                else
                    return "stopped||" & sound volume & "||"
                end if
                set t to current track
                return stateName & "|" & (spotify url of t) & "|" & sound volume & "|" & (name of t) & "|" & (artist of t)
            end tell
        end timeout
        """
        switch run(source) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let descriptor):
            let parts = (descriptor.stringValue ?? "").components(separatedBy: "|")
            guard parts.count >= 5 else { return .failure(.failed(0)) }
            return .success(SpotifySnapshot(
                state: SpotifySnapshot.PlayerState(rawValue: parts[0]) ?? .stopped,
                url: parts[1],
                volume: Int(parts[2]) ?? 0,
                title: parts[3],
                artist: parts[4...].joined(separator: "|")))
        }
    }

    static func setVolume(_ volume: Int) {
        _ = run("with timeout of 3 seconds\ntell application id \"\(bundleID)\" to set sound volume to \(volume)\nend timeout")
    }

    private static func run(_ source: String) -> Result<NSAppleEventDescriptor, Failure> {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            let message = "AppleScript error \(number): \(error[NSAppleScript.errorMessage] ?? "")"
            if message != lastError { appLog(message) }
            lastError = message
            return .failure(number == Int(errAEEventNotPermitted) ? .notPermitted : .failed(number))
        }
        lastError = nil
        return result.map { .success($0) } ?? .failure(.failed(0))
    }
}

enum MenuIcon {
    /// Template speaker glyph; `slashed` swaps the sound waves for a cross.
    static func image(slashed: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.set()
            Glyph.drawSpeaker(in: rect.insetBy(dx: 1, dy: 1), muted: slashed)
            return true
        }
        image.isTemplate = true
        return image
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let muteToggle = NSMenuItem(title: "Mute Ads", action: #selector(toggleMuteAds), keyEquivalent: "")
    private let loginToggle = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let logItem = NSMenuItem(title: "Open Log", action: #selector(openLog), keyEquivalent: "")
    private let helpItem = NSMenuItem(title: "Permissions Help…", action: #selector(showPermissionGuide), keyEquivalent: "")
    private var timer: Timer?
    private var pollInFlight = false
    private var guideShownThisLaunch = false

    private var muteAds: Bool {
        get { UserDefaults.standard.object(forKey: "muteAds") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "muteAds") }
    }

    // Apple Events can block for seconds (or until the user answers the consent prompt),
    // so they run here and never on the main thread. The vars below are touched only on this queue.
    private let worker = DispatchQueue(label: "MuteAdSpot.worker")
    private var mutedByUs = false
    private var volumeBeforeAd = 100

    private struct Display {
        var slashed = false
        var text: String
        var dimmed = false
        var permissionDenied = false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        statusLine.isEnabled = false
        muteToggle.target = self
        loginToggle.target = self
        helpItem.target = self
        logItem.target = self
        menu.addItem(statusLine)
        menu.addItem(.separator())
        menu.addItem(muteToggle)
        menu.addItem(loginToggle)
        menu.addItem(helpItem)
        let menuBarHelp = NSMenuItem(title: "Menu Bar Help…", action: #selector(showMenuBarGuide), keyEquivalent: "")
        menuBarHelp.target = self
        menu.addItem(menuBarHelp)
        menu.addItem(logItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        appLog("Launched (pid \(ProcessInfo.processInfo.processIdentifier), status button: \(statusItem.button != nil))")
        refreshToggles()
        show(Display(text: "Starting…", dimmed: true))
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        // Defer so the status item draws before any modal dialog runs.
        DispatchQueue.main.async { [weak self] in self?.showWelcomeOnce() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Bounded wait: the worker may be stuck on an unanswered consent prompt.
        let done = DispatchSemaphore(value: 0)
        worker.async { self.restoreVolumeIfMuted(); done.signal() }
        _ = done.wait(timeout: .now() + 2)
    }

    private func tick() {
        guard !pollInFlight else { return }
        pollInFlight = true
        let muteAds = self.muteAds
        worker.async { [weak self] in
            guard let self else { return }
            let display = self.poll(muteAds: muteAds)
            DispatchQueue.main.async {
                self.pollInFlight = false
                self.show(display)
                if display.permissionDenied && !self.guideShownThisLaunch {
                    self.guideShownThisLaunch = true
                    self.showPermissionGuide()
                }
            }
        }
    }

    /// Runs on `worker`.
    private func poll(muteAds: Bool) -> Display {
        guard Spotify.isRunning else {
            mutedByUs = false
            return Display(text: "Spotify not running", dimmed: true)
        }
        let started = Date()
        let result = Spotify.snapshot()
        let elapsed = Date().timeIntervalSince(started)
        if elapsed > 2 { appLog(String(format: "Spotify query took %.1fs", elapsed)) }

        let snap: SpotifySnapshot
        switch result {
        case .failure(.notPermitted):
            return Display(text: "Needs permission to control Spotify (see Permissions Help)",
                           dimmed: true, permissionDenied: true)
        case .failure:
            return Display(text: "Can't read Spotify (see Open Log)", dimmed: true)
        case .success(let value):
            snap = value
        }

        if snap.isAd && muteAds {
            if !mutedByUs {
                volumeBeforeAd = snap.volume > 0 ? snap.volume : volumeBeforeAd
                Spotify.setVolume(0)
                mutedByUs = true
                appLog("Muted ad (saved volume \(volumeBeforeAd))")
            }
        } else {
            restoreVolumeIfMuted()
        }

        switch snap.state {
        case _ where snap.isAd && mutedByUs:
            return Display(slashed: true, text: "Ad detected: muted")
        case _ where snap.isAd:
            return Display(text: "Ad playing (ad muting is off)")
        case .playing:
            return Display(text: "Playing: \(snap.title) – \(snap.artist)")
        case .paused:
            return Display(text: "Paused: \(snap.title) – \(snap.artist)", dimmed: true)
        case .stopped:
            return Display(text: "Spotify stopped", dimmed: true)
        }
    }

    /// Runs on `worker`.
    private func restoreVolumeIfMuted() {
        guard mutedByUs else { return }
        Spotify.setVolume(volumeBeforeAd)
        mutedByUs = false
        appLog("Restored volume to \(volumeBeforeAd)")
    }

    private func showWelcomeOnce() {
        guard !UserDefaults.standard.bool(forKey: "welcomed") else { return }
        UserDefaults.standard.set(true, forKey: "welcomed")
        showMenuBarGuide()
    }

    @objc private func showMenuBarGuide() {
        let alert = NSAlert()
        alert.messageText = "Mute Ad Spot is running"
        alert.informativeText = """
        It lives in the menu bar as a speaker icon near the clock. There is no window or Dock icon. Hover over it to see Spotify's status.

        If you don't see the icon, macOS may be hiding it:
        1. Click "Open Menu Bar Settings" below.
        2. Scroll to "Allow in the Menu Bar".
        3. Turn on "Mute Ad Spot".

        On a MacBook with a notch, a full menu bar can also hide new icons behind the notch. Hold ⌘ and drag other icons to make room.
        """
        alert.addButton(withTitle: "Open Menu Bar Settings")
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(logURL)
    }

    private func show(_ display: Display) {
        if statusLine.title != display.text { appLog("Status: \(display.text)") }
        let button = statusItem.button
        button?.image = MenuIcon.image(slashed: display.slashed)
        button?.image?.accessibilityDescription = display.text
        button?.alphaValue = display.dimmed ? 0.5 : 1.0
        button?.toolTip = display.text
        statusLine.title = display.text
    }

    @objc private func showPermissionGuide() {
        let alert = NSAlert()
        alert.messageText = "Allow Mute Ad Spot to control Spotify"
        alert.informativeText = """
        macOS needs your OK before this app can read Spotify's playback and change its volume.

        1. Click "Open System Settings" below.
        2. Go to Privacy & Security > Automation.
        3. Find "Mute Ad Spot" in the list.
        4. Turn on the switch next to "Spotify".

        The icon wakes up on its own once access is granted. If Mute Ad Spot is not listed, quit and reopen it while Spotify is running.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshToggles() {
        muteToggle.state = muteAds ? .on : .off
        loginToggle.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleMuteAds() {
        muteAds.toggle()
        if !muteAds { worker.async { self.restoreVolumeIfMuted() } }
        refreshToggles()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            appLog("Launch at Login failed: \(error)")
        }
        refreshToggles()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
