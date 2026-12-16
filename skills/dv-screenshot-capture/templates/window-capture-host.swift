// WindowCaptureHost — copied by scripts/macos-window-capture.sh into
// <ctx>/tools/WindowCaptureHost/<task>.<run>/Sources/WindowCaptureHost/, next to CaptureRoot.swift,
// which must define `@MainActor func captureRoot() -> some View`.
//
// The real root view runs in a real NSWindow and is driven by mouse events delivered through
// NSWindow.sendEvent. Everything stays in-process and the PNG comes from cacheDisplay, not a
// screen grab, so no Screen Recording, Accessibility or event-posting grant is needed.
//
// argv:  <out-dir> <width> <height> <timeout-seconds>
// stdin: one step per line
//   click <x> <y>   points from the window's top-left, title bar included
//   tap <label>     centre of the one element whose accessibility label or title is <label>
//   wait <seconds>
//   shot <name>     writes <out-dir>/<name>.png at 1x, so a PNG pixel is a click point
// Exit: 0 every step ran, 3 a step failed or the timeout fired, 64 bad argv.

import AppKit
import SwiftUI

// SwiftUI dims prominent controls in a non-key window; a harness window never becomes key when
// the process lacks activation rights, and the evidence should show the active appearance.
final class CaptureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}

@main
@MainActor
enum WindowCaptureHost {
    static var window: CaptureWindow!
    static var outDir = URL(fileURLWithPath: ".")
    static var failed = false

    static func main() {
        let args = CommandLine.arguments
        guard args.count == 5, let width = Double(args[2]), let height = Double(args[3]),
              let limit = Double(args[4]) else {
            FileHandle.standardError.write(Data("usage: WindowCaptureHost <out-dir> <width> <height> <timeout>\n".utf8))
            exit(64)
        }
        outDir = URL(fileURLWithPath: args[1])
        let steps = Array(AnyIterator { readLine() })

        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        window = CaptureWindow(contentRect: NSRect(x: 120, y: 120, width: width, height: height),
                               styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "WindowCaptureHost"
        window.contentView = NSHostingView(rootView: captureRoot())
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)

        // A click that opens a modal or a step list that stalls must not hang the DV stage.
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) {
            FileHandle.standardError.write(Data("timeout after \(limit)s\n".utf8))
            exit(3)
        }
        Task { @MainActor in
            await settle(1.0)
            for step in steps { await perform(step) }
            exit(failed ? 3 : 0)
        }
        app.run()
    }

    static func perform(_ line: String) async {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        switch (parts.first, parts.count) {
        case (nil, _), (.some("#"), _):
            return
        case ("click", 3):
            guard let x = Double(parts[1]), let y = Double(parts[2]) else { return reject(line) }
            click(x: x, yFromTop: y)
            await settle(0.35)
        case ("tap", let n) where n >= 2:
            await enableAccessibilityTree()
            tap(parts.dropFirst().joined(separator: " "))
            await settle(0.35)
        case ("wait", 2):
            guard let seconds = Double(parts[1]) else { return reject(line) }
            await settle(seconds)
        case ("shot", 2):
            capture(parts[1])
        default:
            reject(line)
        }
    }

    static func reject(_ line: String) {
        FileHandle.standardError.write(Data("bad step: \(line)\n".utf8))
        failed = true
    }

    static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
    }

    static func click(x: Double, yFromTop: Double) {
        // Window coordinates grow upward from the frame's bottom edge; steps use the PNG's frame.
        send(at: NSPoint(x: x, y: window.frame.height - yFromTop), step: "click \(x) \(yFromTop)")
    }

    // The process's own accessibility tree is plain Objective-C calls, so no TCC grant. Swift
    // sees NSAccessibility members as both methods and properties, so read them by key.
    // Several matches with exactly one button resolve to the button: a label often repeats as
    // static text beside its control.
    static var accessibilityReady = false

    // SwiftUI builds its accessibility nodes only once an assistive client asks; this is the
    // attribute VoiceOver sets on the app, and the tree needs a moment to appear after it.
    static func enableAccessibilityTree() async {
        guard !accessibilityReady else { return }
        accessibilityReady = true
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"),
                      with: NSNumber(value: true), with: "AXEnhancedUserInterface")
        await settle(0.5)
    }

    static func axValue(_ object: NSObject, _ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }

    // `<label> @<n>` picks the n-th button with that label in tree order: a pushed screen with
    // its own Back button also has the toolbar's, and the app should not change for a capture.
    static func tap(_ spec: String) {
        var label = spec
        var ordinal: Int?
        if let at = spec.range(of: " @", options: .backwards),
           let n = Int(spec[at.upperBound...]), n >= 1 {
            label = String(spec[..<at.lowerBound])
            ordinal = n
        }
        var matches: [NSObject] = []
        var seen: [String] = []
        func walk(_ node: NSObject, depth: Int) {
            guard depth < 64 else { return }
            let names = [axValue(node, "accessibilityLabel"), axValue(node, "accessibilityTitle")]
                .compactMap { $0 as? String }.filter { !$0.isEmpty }
            seen += names
            if names.contains(label) { matches.append(node) }
            for child in axValue(node, "accessibilityChildren") as? [NSObject] ?? [] {
                walk(child, depth: depth + 1)
            }
        }
        // The window, not its content view: a pushed screen's back button lives in the toolbar.
        walk(window, depth: 0)
        let buttons = matches.filter {
            (axValue($0, "accessibilityRole") as? String) == NSAccessibility.Role.button.rawValue
        }
        let pool = buttons.isEmpty ? matches : buttons
        let target: NSObject?
        if let ordinal {
            target = ordinal <= pool.count ? pool[ordinal - 1] : nil
        } else {
            target = matches.count == 1 ? matches.first : (buttons.count == 1 ? buttons.first : nil)
        }
        guard let target, let screen = (axValue(target, "accessibilityFrame") as? NSValue)?.rectValue
        else {
            let reason = matches.isEmpty ? "no element labelled"
                : ordinal == nil ? "\(matches.count) elements labelled" : "only \(pool.count) labelled"
            let hint = ordinal == nil && pool.count > 1 ? "; pick one with `tap \(label) @1` … `@\(pool.count)`" : ""
            let have = Array(Set(seen)).sorted().prefix(20).joined(separator: ", ")
            return reject("tap \(spec): \(reason) '\(label)'\(hint) (labels: \(have.isEmpty ? "none" : have))")
        }
        let frame = window.convertFromScreen(screen)
        send(at: NSPoint(x: frame.midX, y: frame.midY), step: "tap \(spec)")
    }

    static func send(at point: NSPoint, step: String) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) else { return reject(step) }
            window.sendEvent(event)
        }
        print(step)
    }

    static func capture(_ name: String) {
        // The theme frame, not the content view, so the title bar is in the shot and the PNG
        // frame equals the click frame.
        guard let view = window.contentView?.superview else { return reject("shot \(name)") }
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return reject("shot \(name)") }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = outDir.appendingPathComponent("\(name).png")
        do {
            guard let data = rep.representation(using: .png, properties: [:]) else {
                return reject("shot \(name)")
            }
            try data.write(to: url)
            print("shot \(name).png \(Int(size.width))x\(Int(size.height))")
        } catch {
            reject("shot \(name): \(error.localizedDescription)")
        }
    }
}
