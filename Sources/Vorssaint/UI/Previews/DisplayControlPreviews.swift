// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// Xcode canvas previews of the Displays UI. They read this Mac's real
// displays through the shared services, so what the canvas shows is what the
// panel would show. DEBUG only: build.sh never defines it, so these stay out
// of every shipped build and only Xcode (opening Package.swift) compiles them.
#if DEBUG
import SwiftUI

#Preview("Displays – menu panel") {
    ScrollView {
        DisplayControlSection(collapsible: false)
            .padding(12)
    }
    .frame(width: 332, height: 640)
}

#Preview("Displays – Settings cards") {
    ScrollView {
        DisplayControlCards()
            .padding(20)
    }
    .frame(width: 640, height: 800)
}
#endif

#if DEBUG
import AppKit
import SwiftUI

/// `Vorssaint --render-display-previews <folder>` (Xcode Debug build only)
/// draws the Displays UI with this Mac's real displays into PNGs, off screen,
/// so it can be checked without opening the menu bar panel. It reads display
/// state and changes nothing; settings stay in memory.
@MainActor
enum DisplayPreviewSnapshots {
    static func runIfRequestedAndExit() {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-display-previews") else { return }
        let folder = URL(fileURLWithPath: args.indices.contains(flag + 1) ? args[flag + 1] : ".")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        // In memory only: the registration domain is never written to disk.
        UserDefaults.standard.register(defaults: [
            AppFeature.displayControl.availabilityKey: true,
            AppFeature.brightness.availabilityKey: true,
            DefaultsKey.brightnessControlEnabled: true
        ])
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        DisplayControlService.shared.syncWithPreferences()
        BrightnessService.shared.syncWithPreferences()
        settle(1.5)

        let shots: [(String, CGFloat, AnyView)] = [
            ("panel-section", 308, AnyView(DisplayControlSection(collapsible: false))),
            ("panel-all-resolutions", 308, AnyView(allResolutions(compact: true))),
            ("settings-cards", 640, AnyView(DisplayControlCards())),
            ("settings-all-resolutions", 560, AnyView(allResolutions(compact: false)))
        ]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for (name, width, view) in shots {
                let suffix = appearance == .darkAqua ? "-dark" : ""
                render(view, width: width, appearance: appearance,
                       to: folder.appendingPathComponent("\(name)\(suffix).png"))
            }
        }
        print("Rendered Displays previews into \(folder.path)")
        exit(0)
    }

    private static func allResolutions(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(DisplayControlService.shared.displays) { display in
                Text(display.name).font(.headline)
                DisplayResolutionTiles(display: display, compact: compact, showsAllInitially: true)
            }
        }
    }

    private static func render(_ view: AnyView, width: CGFloat, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: view
            .padding(12)
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: width, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderFrontRegardless()
        settle(0.6)                      // onAppear, refresh and expansion
        let size = host.fittingSize
        window.setContentSize(size)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        settle(0.6)                      // scroll-to-current after the resize
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }

    private static func settle(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}
#endif
