//
//  MenuBarController.swift
//  DisplayArranger
//
//  Created by Ole Christian Sollid on 04/12/2025.
//
import AppKit
import ServiceManagement
import SwiftUI

class MenuBarController: NSObject, ObservableObject {
    let displayManager = DisplayManager()
    @Published private(set) var launchAtStartupEnabled = false
    @Published private(set) var availableUpdate: AvailableUpdate?
    @Published private(set) var restoreAutomaticallyEnabled: Bool

    private static let restoreAutomaticallyKey = "restoreLayoutsAutomatically"
    private lazy var layoutRestorer = LayoutRestorer(displayManager: displayManager) { [weak self] in
        self?.restoreAutomaticallyEnabled ?? false
    }

    private let popover = NSPopover()
    private weak var statusButton: NSStatusBarButton?
    private let updateChecker = UpdateChecker()

    override init() {
        UserDefaults.standard.register(defaults: [Self.restoreAutomaticallyKey: true])
        restoreAutomaticallyEnabled = UserDefaults.standard.bool(forKey: Self.restoreAutomaticallyKey)
        super.init()
        launchAtStartupEnabled = isLaunchAtStartupEnabled()
        checkForUpdate()
    }

    /// Starts remembering arrangements and restoring them when displays reconnect.
    func startLayoutRestoring() {
        layoutRestorer.start()
    }

    func configureStatusItem(_ statusItem: NSStatusItem) {
        guard let button = statusItem.button else { return }

        statusButton = button
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 560, height: 390)
        popover.contentViewController = NSHostingController(
            rootView: ArrangeDisplaysPopoverView(controller: self)
        )
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }

        launchAtStartupEnabled = isLaunchAtStartupEnabled()
        checkForUpdate()

        guard let button = statusButton else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func closePopover() {
        popover.performClose(nil)
    }

    func apply(_ displays: [DisplayInfo]) {
        displayManager.apply(displays)
        layoutRestorer.userDidApply()
    }

    func currentLayout() -> DisplayLayoutSnapshot? {
        displayManager.currentLayout()
    }

    func setLaunchAtStartup(enabled: Bool) {
        if enabled {
            enableLaunchAtStartup()
        } else {
            disableLaunchAtStartup()
        }

        launchAtStartupEnabled = isLaunchAtStartupEnabled()
    }

    func setRestoreAutomatically(enabled: Bool) {
        restoreAutomaticallyEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.restoreAutomaticallyKey)
        if enabled {
            layoutRestorer.restoreNow()
        }
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Update notice

    /// Throttled by UpdateChecker, so it its cheap to call when the popover opens.
    private func checkForUpdate() {
        updateChecker.checkIfNeeded { [weak self] update in
            self?.availableUpdate = update
        }
    }

    func openAvailableUpdate() {
        guard let availableUpdate else { return }
        NSWorkspace.shared.open(availableUpdate.url)
        closePopover()
    }

    // MARK: - Launch at startup helpers

    private func isLaunchAtStartupEnabled() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    private func enableLaunchAtStartup() {
        do {
            try SMAppService.mainApp.register()
            log("Launch at startup enabled")
        } catch {
            log("Failed to enable launch at startup: \(error)")
        }
    }

    private func disableLaunchAtStartup() {
        do {
            try SMAppService.mainApp.unregister()
            log("Launch at startup disabled")
        } catch {
            log("Failed to disable launch at startup: \(error)")
        }
    }
}
