import SwiftUI

@main
struct BrewMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var timer: Timer?
    var outdatedCount = 0
    var packages: [String] = []
    var lastUpdateTime: Date?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Check if already running
        let runningApps = NSWorkspace.shared.runningApplications
        let instances = runningApps.filter { $0.bundleIdentifier == "com.brewmenubar.app" }
        if instances.count > 1 {
            NSApp.terminate(nil)
            return
        }
        
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "arrow.up.circle", accessibilityDescription: "Brew Updates")
            button.image?.isTemplate = true
            button.imagePosition = .imageLeading
            button.action = #selector(showMenu)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        
        updateBrewStatus()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            self.updateBrewStatus()
        }
    }
    
    @objc func showMenu() {
        let menu = NSMenu()
        
        menu.addItem(NSMenuItem(title: "\(outdatedCount) outdated packages", action: nil, keyEquivalent: ""))
        
        if let lastUpdate = lastUpdateTime {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            let timeString = formatter.localizedString(for: lastUpdate, relativeTo: Date())
            menu.addItem(NSMenuItem(title: "Last checked: \(timeString)", action: nil, keyEquivalent: ""))
        }
        
        if !packages.isEmpty {
            menu.addItem(NSMenuItem.separator())
            for pkg in packages.prefix(10) {
                let item = NSMenuItem(title: pkg, action: #selector(upgradePackage(_:)), keyEquivalent: "")
                item.representedObject = pkg.split(separator: ":").first.map(String.init)
                menu.addItem(item)
            }
            if packages.count > 10 {
                menu.addItem(NSMenuItem(title: "... \(packages.count - 10) more", action: nil, keyEquivalent: ""))
            }
        }
        
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Refresh", action: #selector(updateBrewStatus), keyEquivalent: "r"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Upgrade All", action: #selector(upgradeAll), keyEquivalent: "u"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }
    
    @objc func updateBrewStatus() {
        // Show checking state
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Checking")
            button.image?.isTemplate = true
            button.imagePosition = .imageLeading
            button.title = " ..."
        }
        
        Task {
            let (count, pkgs) = await fetchBrewUpdates()
            await MainActor.run {
                self.outdatedCount = count
                self.packages = pkgs
                self.lastUpdateTime = Date()
                self.updateIconColor()
            }
        }
    }
    
    func updateIconColor() {
        guard let button = statusItem?.button else { return }
        
        let symbolName: String
        if outdatedCount > 5 {
            symbolName = "exclamationmark.circle.fill"
        } else if outdatedCount > 0 {
            symbolName = "arrow.up.circle.fill"
        } else {
            symbolName = "checkmark.circle"
        }
        
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Brew Updates") {
            image.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.title = " \(outdatedCount)"
        }
    }
    
    @objc func upgradePackage(_ sender: NSMenuItem) {
        guard let packageName = sender.representedObject as? String else { return }
        
        Task {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
            process.arguments = ["upgrade", packageName]
            
            try? process.run()
            process.waitUntilExit()
            
            await MainActor.run {
                updateBrewStatus()
            }
        }
    }
    
    @objc func upgradeAll() {
        Task {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
            process.arguments = ["upgrade"]
            
            try? process.run()
            process.waitUntilExit()
            
            await MainActor.run {
                updateBrewStatus()
            }
        }
    }
    
    func fetchBrewUpdates() async -> (Int, [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        process.arguments = ["outdated", "--verbose"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            let lines = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            
            let packages = lines.compactMap { line -> String? in
                // Format: package (current) < latest
                let parts = line.split(separator: " ")
                guard parts.count >= 4 else { return line }
                let name = String(parts[0])
                let current = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                let latest = String(parts[3])
                return "\(name): \(current) → \(latest)"
            }
            
            return (packages.count, packages)
        } catch {
            return (0, [])
        }
    }
    
    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }
}
