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
        
        if !packages.isEmpty {
            menu.addItem(NSMenuItem.separator())
            for pkg in packages.prefix(10) {
                menu.addItem(NSMenuItem(title: pkg, action: nil, keyEquivalent: ""))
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
        Task {
            let (count, pkgs) = await fetchBrewUpdates()
            await MainActor.run {
                self.outdatedCount = count
                self.packages = pkgs
                if let button = statusItem?.button {
                    button.title = " \(count)"
                }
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
        process.arguments = ["outdated", "--quiet"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            let packages = output.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            return (packages.count, packages)
        } catch {
            return (0, [])
        }
    }
    
    @objc func quit() {
        NSApplication.shared.terminate(nil)
    }
}
