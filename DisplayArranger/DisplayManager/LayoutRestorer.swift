//
//  LayoutRestorer.swift
//  DisplayArranger
//
//  Watches for display changes. When the user rearranges the same set of
//  displays (here or in System Settings) the arrangement is remembered; when a
//  display connects or disconnects the remembered arrangement is put back, if
//  restoring is turned on.
//
//

import AppKit

final class LayoutRestorer {
    /// How long to wait for macOS to finish a burst of screen changes
    private static let settleDelay: TimeInterval = 1.0
    /// After restoring, macOS may still shuffle a reconnected display for a few
    /// seconds. Changes in this window are treated as macos and not user
    private static let restoreGracePeriod: TimeInterval = 6.0
    private static let maxRestoreAttempts = 3

    private let displayManager: DisplayManager
    private let store: LayoutMemoryStore
    private var memory: LayoutMemory
    private let isEnabled: () -> Bool

    /// Set of connected displays seen last time, or nil before the first check
    private var lastConfiguration: Set<CGDirectDisplayID>?
    private var pending: DispatchWorkItem?
    private var graceUntil: Date?
    private var restoreAttempts = 0

    init(displayManager: DisplayManager,
         store: LayoutMemoryStore = LayoutMemoryStore(),
         isEnabled: @escaping () -> Bool) {
        self.displayManager = displayManager
        self.store = store
        self.memory = store.load()
        self.isEnabled = isEnabled
    }

    /// Starts watching and restores right away, for displays that were already
    /// connected when the app launched
    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        settle()
    }

    /// Restores the remembered arrangement now, if there is one. Used when the
    /// user turns restoring on
    func restoreNow() {
        restoreAttempts = 0
        restore(displayManager.currentLayout()?.displays ?? [])
    }

    /// The user applied an arrangement in the app: whatever macos reports next
    /// is theirs to keep, even right after a restore
    func userDidApply() {
        graceUntil = nil
    }

    @objc private func screenParametersChanged() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settle() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    private func settle() {
        pending = nil
        let displays = displayManager.currentLayout()?.displays ?? []
        let configuration = Set(displays.map(\.id))
        let configurationChanged = configuration != lastConfiguration
        lastConfiguration = configuration

        if configurationChanged {
            // A display got added or removed, macos may have forgotten where it was
            restoreAttempts = 0
            restore(displays)
        } else if let graceUntil, Date() < graceUntil {
            // Still settling after a restore, put it back again if macos moved it.
            restore(displays)
        } else {
            remember(displays)
        }
    }

    private func restore(_ displays: [DisplayInfo]) {
        guard isEnabled(), restoreAttempts < Self.maxRestoreAttempts,
              let restored = memory.restoredLayout(for: displays) else { return }

        restoreAttempts += 1
        graceUntil = Date().addingTimeInterval(Self.restoreGracePeriod)
        log("Restoring saved arrangement for \(restored.count) displays")
        displayManager.apply(restored)
    }

    private func remember(_ displays: [DisplayInfo]) {
        guard !displays.isEmpty else { return }
        var updated = memory
        updated.record(displays)
        guard updated != memory else { return }
        memory = updated
        store.save(memory)
        log("Saved arrangement for \(displays.count) displays")
    }
}
