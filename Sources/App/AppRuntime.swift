import AppKit
import InputMethodKit
import Carbon

@MainActor
final class AppRuntime {
    static let shared = AppRuntime()
    let reader = SelectionReader()
    let settings = AppSettings()
    let engine = RimeEngine()
    let candidates = CandidatePanel()
    let history = HistoryStore(url: AppPaths.support.appendingPathComponent("history.sqlite"))
    lazy var voice = VoiceCoordinator(settings: settings, history: history)
    private(set) var globalTarget: GlobalVoiceTarget?

    func toggleGlobalVoice() {
        if voice.busy {
            if globalTarget != nil { voice.toggle() }
            return
        }
        guard let target = GlobalVoiceTarget() else { NSSound.beep(); return }
        globalTarget = target
        voice.toggle()
        if !voice.busy { globalTarget = nil }
    }

    weak var activeController: InputController?
    var asciiMode = false
    var preferences: SettingsProcess?
    private lazy var voicePanel = VoicePanel(voice: voice)
    private var observers: [NSObjectProtocol] = []
    private var pointerMonitors: [Any] = []

    func start() {
        do { try AppPaths.prepare() }
        catch { showError(error) }
        voice.insertText = { [weak self] text in
            if let target = self?.globalTarget { return await target.insert(text) }
            return await self?.activeController?.insertVoice(text) ?? false
        }
        voice.didChange = { [weak self] in self?.updateVoicePanel() }
        let pointerEvents: NSEvent.EventTypeMask = [
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel
        ]
        let cancelShift = { [weak self] in
            MainActor.assumeIsolated { self?.activeController?.cancelShiftShortcut() }
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: pointerEvents, handler: { _ in cancelShift() }) {
            pointerMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: pointerEvents, handler: { event in
            cancelShift()
            return event
        }) {
            pointerMonitors.append(monitor)
        }
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let selected = InputInstaller.isSelected
                if !selected {
                    self.asciiMode = false
                    self.activeController?.deactivateServer(nil)
                    self.candidates.hide()
                }
                if self.globalTarget == nil { self.voice.inputSourceDidChange(selected: selected) }
            }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.globalTarget?.interruptWindowFallback()
                if self.activeController?.isCurrentInputTarget() == false { self.activeController?.deactivateServer(nil) }
            }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reader.stop(); if self?.voice.busy == true { self?.voice.cancel() } }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reader.stop(); if self?.voice.busy == true { self?.voice.cancel() } }
        })
        reader.configure(settings.value)
        observers.append(NotificationCenter.default.addObserver(forName: .voiceTextSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let value = self.settings.value
                if !value.voiceEnabled && self.voice.busy {
                    self.voice.cancel()
                }
                self.reader.configure(value)
            }
        })
        settings.onEdit = { [weak self] value in self?.preferences?.update(value) }
        observers.append(NotificationCenter.default.addObserver(forName: .voiceTextHistoryChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.preferences?.updateHistory(self.voice.lastText)
            }
        })
        engine.prepare()
    }
    func showSettings() {
        activeController?.finishComposition(); candidates.hide()
        if let preferences, preferences.running {
            preferences.show()
            return
        }
        do { preferences = try SettingsProcess(runtime: self) }
        catch { showError(error) }
    }
    private func updateVoicePanel() {
        if voice.busy { reader.stop() } else { globalTarget = nil }
        preferences?.updateVoice(voice)
        voicePanel.refreshStatus()
    }
    func shutdown() {
        preferences?.close()
        reader.unregister()
        reader.stop()
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors.removeAll()
        if voice.busy { voice.cancel() }
        activeController?.deactivateServer(nil)
        engine.shutdown()
    }
    func showError(_ error: Error) {
        let alert = NSAlert(); alert.messageText = "VoiceText"; alert.informativeText = error.localizedDescription; alert.runModal()
    }
}

@MainActor
final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    private let settingsOnly: Bool
    init(settingsOnly: Bool) { self.settingsOnly = settingsOnly }
    @objc func openPreferences() {
        if settingsOnly { SettingsSession.shared.show() }
        else { AppRuntime.shared.showSettings() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if settingsOnly { SettingsSession.shared.start(); return }
        AppRuntime.shared.start()
        if CommandLine.arguments.contains("--settings") || CommandLine.arguments.contains("--voice-test") || Bundle.main.bundleURL.standardizedFileURL != InputInstaller.destination.standardizedFileURL {
            AppRuntime.shared.showSettings()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { openPreferences(); return true }
    func applicationWillTerminate(_ notification: Notification) {
        if settingsOnly { SettingsSession.shared.flush() }
        else { AppRuntime.shared.shutdown() }
    }
}
