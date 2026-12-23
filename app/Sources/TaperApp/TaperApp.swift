import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox
import TaperDomain
import TaperComposition

@main
@available(macOS 14.2, *)
struct TaperMenuBarApp: App {
    @NSApplicationDelegateAdaptor(TaperAppDelegate.self) private var appDelegate
    var body: some Scene { Settings { EmptyView() } } // settings live inside the popover
}

/// NSStatusItem + NSPopover instead of `MenuBarExtra(.window)`: MenuBarExtra never shrinks its
/// window when content gets shorter (empty band, content pinned to the bottom) and paints its own
/// background under ours. NSPopover tracks the SwiftUI size and provides the native surface.
@MainActor
@available(macOS 14.2, *)
final class TaperAppDelegate: NSObject, NSApplicationDelegate {
    lazy var store = MixerStore()
    private lazy var floatingController = FloatingWindowController()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var shushSubscription: AnyCancellable?
    private var appearanceSubscription: AnyCancellable?
    private var hotKeySubscription: AnyCancellable?
    private var openMixerHotKey: GlobalHotKey?
    private var volumeKeysSubscription: AnyCancellable?
    private lazy var volumeKeys = ForegroundVolumeKeys { [weak self] pid, bundleID, delta in
        self?.adjustForegroundVolume(pid: pid, bundleID: bundleID, delta: delta)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if SnapshotRenderer.runIfRequested() {
            NSApp.terminate(nil)
            return
        }

        // Single instance: two Tapers would each tap the same app and replay their own copy,
        // so one instance's slider could never quiet the other's output.
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil)
            return
        }

        // Start at launch, not on first open, so taps/ducking/config-watch run after login.
        store.start()

        let host = NSHostingController(rootView: mixerView())
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuBarGlyph.image
        item.button?.target = self
        item.button?.action = #selector(togglePopover(_:))
        statusItem = item

        // Theme: set on NSApp so the popover window, mini panel and HUD all follow.
        // (SwiftUI's preferredColorScheme does not reach an NSPopover's window.)
        appearanceSubscription = store.$state
            .map(\.config.ui.appearance)
            .removeDuplicates()
            .sink { [weak self] mode in
                let appearance: NSAppearance? = switch mode {
                case "light": NSAppearance(named: .aqua)
                case "dark": NSAppearance(named: .darkAqua)
                default: nil // follow System Settings
                }
                NSApp.appearance = appearance
                self?.popover.appearance = appearance // NSPopover keeps its own; it ignores NSApp's
            }

        hotKeySubscription = store.$state
            .map(\.config.ui.openMixerHotkey)
            .removeDuplicates()
            .sink { [weak self] enabled in
                guard let self else { return }
                self.openMixerHotKey?.unregister()
                self.openMixerHotKey = enabled
                    ? GlobalHotKey(keyCode: kVK_ANSI_V, modifiers: optionKey | cmdKey) { [weak self] in self?.toggleFromHotKey() }
                    : nil
            }

        volumeKeysSubscription = store.$state
            .map(\.config.ui.foregroundVolumeKeys)
            .removeDuplicates()
            .sink { [weak self] enabled in self?.volumeKeys.setEnabled(enabled) }

        shushSubscription = store.$state
            .map(\.lastShushNotice)
            .removeDuplicates()
            .compactMap { $0 }
            .sink { [weak self] notice in
                guard let self else { return }
                if notice.holidayMode {
                    self.floatingController.showShush(style: self.store.state.config.lab.holidayTheme, appName: notice.displayName)
                    return
                }
                let maxGain = self.store.state.config.audio.maxGain
                self.floatingController.showHUD(
                    title: notice.volume.map { "\(notice.displayName) · \(Int(round($0 * 100)))%" } ?? "\(notice.displayName) · Muted",
                    subtitle: notice.reason,
                    volumeRatio: (notice.volume ?? 0) / maxGain,
                    surface: self.store.state.config.ui.surface
                )
            }
    }

    func applicationWillTerminate(_ notification: Notification) {
        volumeKeys.setEnabled(false)
    }

    private func mixerView() -> MixerPopoverView {
        MixerPopoverView(store: store, floatingController: floatingController, volumeKeys: volumeKeys)
    }

    private func adjustForegroundVolume(pid: Int32?, bundleID: String?, delta: Float) {
        let surface = store.state.config.ui.surface
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier,
              let channel = ForegroundVolumePolicy.channel(in: store.state, bundleID: bundleID, pid: pid) else {
            floatingController.showHUD(title: "No audio in the front app", subtitle: "Switch to an app that’s playing audio.",
                                       volumeRatio: nil, surface: surface)
            return
        }

        store.send(.adjustVolume(bundleID: channel.id, delta: delta))
        guard let updated = store.state.channels.first(where: { $0.id == channel.id }) else { return }
        let percent = (Double(updated.volume) * 100).formatted(.number.precision(.fractionLength(0)))
        let maxGain = store.state.config.audio.maxGain
        floatingController.showHUD(
            title: updated.displayName,
            subtitle: updated.effectiveMuted ? "\(percent)% · Muted" : "\(percent)%",
            volumeRatio: maxGain > 0 ? updated.volume / maxGain : 0,
            surface: surface
        )
    }

    private func toggleFromHotKey() {
        if let button = statusItem?.button { togglePopover(button) }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            // Always open on the mixer: a fresh root view resets the Settings drill-in (and any
            // other transient page state) left over from the last time the popover was open.
            (popover.contentViewController as? NSHostingController<MixerPopoverView>)?.rootView = mixerView()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            // Become key immediately: otherwise the first click inside is spent activating the app.
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
