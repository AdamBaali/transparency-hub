// Native AppKit window and menu host for the SwiftUI Transparency Hub interface.
import Cocoa
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    let store = HubStore()
    var window: NSWindow!

    func applicationDidFinishLaunching(_ note: Notification) {
        setupMainMenu()
        // THUB_APPEARANCE=light or dark forces an appearance, for screenshots of both modes.
        switch ProcessInfo.processInfo.environment["THUB_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }

        let screenshotDir = ProcessInfo.processInfo.environment["THUB_SCREENSHOT_DIR"]
        let hosting = NSHostingController(rootView: ContentView(store: store))
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 860)
        let w = screenshotDir != nil ? 1180.0 : min(1140, screenFrame.width * 0.85)
        let h = screenshotDir != nil ? 800.0 : min(780, screenFrame.height * 0.85)

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Transparency Hub"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 820, height: 560)
        window.contentViewController = hosting
        window.delegate = self
        if let screenshotDir {
            window.appearance = NSAppearance(named: ProcessInfo.processInfo.environment["THUB_APPEARANCE"] == "dark" ? .darkAqua : .aqua)
            window.setFrame(NSRect(x: 80, y: 80, width: w, height: h), display: true)
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            captureScreenshots(to: screenshotDir)
        } else {
            window.center()
            window.setFrameAutosaveName("TransparencyHubMainWindow")
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            store.startTimer()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["THUB_SCREENSHOT_DIR"] == nil,
           !(window?.isMiniaturized ?? false) {
            store.startTimer()
            store.refresh(userInitiated: false)
        }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        store.stopTimer()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["THUB_SCREENSHOT_DIR"] == nil {
            store.startTimer()
            store.refresh(userInitiated: false)
        }
    }

    func windowWillClose(_ notification: Notification) {
        store.stopTimer()
    }

    // MARK: - Main Menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Transparency Hub", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Transparency Hub", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Transparency Hub", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let expMD = fileMenu.addItem(withTitle: "Export Markdown Report…", action: #selector(exportMarkdownAction(_:)), keyEquivalent: "E")
        expMD.keyEquivalentModifierMask = [.command, .shift]
        expMD.target = self
        let expJSON = fileMenu.addItem(withTitle: "Export JSON Report…", action: #selector(exportJSONAction(_:)), keyEquivalent: "")
        expJSON.target = self
        let copyMD = fileMenu.addItem(withTitle: "Copy Markdown Summary", action: #selector(copyMarkdownAction(_:)), keyEquivalent: "")
        copyMD.target = self
        fileMenu.addItem(.separator())
        let hideItem = fileMenu.addItem(withTitle: "Hide Personal Details", action: #selector(toggleHidePersonalDetailsAction(_:)), keyEquivalent: "")
        hideItem.target = self
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let findItem = editMenu.addItem(withTitle: "Find…", action: #selector(focusSearchAction(_:)), keyEquivalent: "f")
        findItem.target = self
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View menu
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let refreshItem = viewMenu.addItem(withTitle: "Refresh", action: #selector(refreshAction(_:)), keyEquivalent: "r")
        refreshItem.target = self
        viewMenu.addItem(.separator())
        let simpleItem = viewMenu.addItem(withTitle: "Simple View", action: #selector(simpleModeAction(_:)), keyEquivalent: "1")
        simpleItem.target = self
        let detailedItem = viewMenu.addItem(withTitle: "Detailed View", action: #selector(detailedModeAction(_:)), keyEquivalent: "2")
        detailedItem.target = self
        viewMenu.addItem(.separator())
        let overviewTabItem = viewMenu.addItem(withTitle: "Who Can See This Mac", action: #selector(overviewTabAction(_:)), keyEquivalent: "1")
        overviewTabItem.keyEquivalentModifierMask = [.command, .option]
        overviewTabItem.target = self
        let reportsTabItem = viewMenu.addItem(withTitle: "osquery Reports", action: #selector(reportsTabAction(_:)), keyEquivalent: "2")
        reportsTabItem.keyEquivalentModifierMask = [.command, .option]
        reportsTabItem.target = self
        viewMenu.addItem(.separator())
        let unlockItem = viewMenu.addItem(withTitle: "Unlock osquery Reports…", action: #selector(unlockOsqueryAction(_:)), keyEquivalent: "")
        unlockItem.target = self
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    @objc private func focusSearchAction(_ sender: Any?) {
        if let items = window?.toolbar?.items {
            for item in items {
                if let searchItem = item as? NSSearchToolbarItem {
                    searchItem.beginSearchInteraction()
                    return
                }
            }
        }
        func findSearchField(in view: NSView?) -> NSSearchField? {
            guard let view else { return nil }
            if let sf = view as? NSSearchField { return sf }
            for sub in view.subviews {
                if let hit = findSearchField(in: sub) { return hit }
            }
            return nil
        }
        if let sf = findSearchField(in: window?.contentView?.superview) {
            window.makeFirstResponder(sf)
        }
    }

    @objc private func refreshAction(_ sender: Any?) { store.refresh(userInitiated: true) }
    @objc private func simpleModeAction(_ sender: Any?) { store.mode = .simple }
    @objc private func detailedModeAction(_ sender: Any?) { store.mode = .detailed }
    @objc private func overviewTabAction(_ sender: Any?) { store.tab = .overview }
    @objc private func reportsTabAction(_ sender: Any?) { store.tab = .reports }
    @objc private func unlockOsqueryAction(_ sender: Any?) { store.unlockOsqueryAsAdmin() }
    @objc private func exportMarkdownAction(_ sender: Any?) { store.exportMarkdown() }
    @objc private func exportJSONAction(_ sender: Any?) { store.exportJSON() }
    @objc private func copyMarkdownAction(_ sender: Any?) { store.copyMarkdownSummary() }
    @objc private func toggleHidePersonalDetailsAction(_ sender: Any?) { store.hidePersonalDetails.toggle() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleHidePersonalDetailsAction(_:)):
            menuItem.state = store.hidePersonalDetails ? .on : .off
            return true
        case #selector(exportMarkdownAction(_:)),
             #selector(exportJSONAction(_:)),
             #selector(copyMarkdownAction(_:)):
            return store.data != nil
        case #selector(unlockOsqueryAction(_:)):
            return store.needsAdminForOsquery && store.collectorStatus != .prompting
        default:
            return true
        }
    }

    // MARK: - Screenshot Automation

    private func captureScreenshots(to dirPath: String) {
        let outDir = URL(fileURLWithPath: dirPath)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        Task { @MainActor [weak self] in
            guard let self else { return }
            while self.store.data == nil {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            try? await Task.sleep(nanoseconds: 500_000_000)

            let listeningID = self.store.data?.reports.first(where: { $0.title == "listening_ports" })?.id
                ?? self.store.data?.reports.first?.id
            let shots: [(String, HubTab, ViewMode, String?)] = [
                ("native-overview.png", .overview, .simple, nil),
                ("native-osquery.png", .reports, .simple, nil),
                ("native-report-detail.png", .reports, .detailed, listeningID),
            ]

            for (filename, tab, mode, reportID) in shots {
                self.store.tab = tab
                self.store.mode = mode
                if let reportID { self.store.selectedReportID = reportID }
                try? await Task.sleep(nanoseconds: 700_000_000)
                let outFile = outDir.appendingPathComponent(filename)
                let sc = Process()
                sc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                sc.arguments = ["-l", String(self.window.windowNumber), "-o", "-x", outFile.path]
                sc.standardOutput = FileHandle.nullDevice
                sc.standardError = FileHandle.nullDevice
                let capturedViaSC: Bool
                if (try? sc.run()) != nil {
                    sc.waitUntilExit()
                    capturedViaSC = sc.terminationStatus == 0 && FileManager.default.fileExists(atPath: outFile.path)
                } else {
                    capturedViaSC = false
                }
                if !capturedViaSC, let view = self.window.contentView?.superview ?? self.window.contentView {
                    view.layoutSubtreeIfNeeded()
                    view.displayIfNeeded()
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        if let png = rep.representation(using: .png, properties: [:]) {
                            try? png.write(to: outFile)
                        }
                    }
                }
            }
            NSApp.terminate(nil)
        }
    }
}

func runApp() -> Never {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
    exit(0)
}
