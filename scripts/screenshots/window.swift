// window list            the app's windows: id x y width height
// window resize          a larger, sharper display mode
// window click X Y       a mouse click at a point of the screen
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
if arguments.count == 4, arguments[1] == "click", let x = Double(arguments[2]), let y = Double(arguments[3]) {
    let point = CGPoint(x: x, y: y)
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(150_000)
    }
} else if arguments.count == 2, arguments[1] == "resize" {
    // The sharpest mode of at least 1440 points, or else the largest one.
    let display = CGMainDisplayID()
    let all = CGDisplayCopyAllDisplayModes(display, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary)
        as? [CGDisplayMode] ?? []
    for mode in all { print(mode.width, mode.height, "pixels", mode.pixelWidth, mode.pixelHeight) }
    let best = all.max { a, b in
        func rank(_ m: CGDisplayMode) -> (Int, Int) {
            (m.width >= 1440 && m.pixelWidth > m.width ? 1 : 0, m.width * m.height)
        }
        return rank(a) < rank(b)
    }
    if let best {
        var config: CGDisplayConfigRef?
        CGBeginDisplayConfiguration(&config)
        CGConfigureDisplayWithDisplayMode(config, display, best, nil)
        print("chosen", best.width, best.height, best.pixelWidth, CGCompleteDisplayConfiguration(config, .forSession).rawValue)
    }
} else {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    for window in windows where window[kCGWindowOwnerName as String] as? String == "Mangatranslator"
        && window[kCGWindowLayer as String] as? Int == 0 {
        let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
        print(window[kCGWindowNumber as String] ?? 0, Int(bounds["X"] ?? 0), Int(bounds["Y"] ?? 0),
              Int(bounds["Width"] ?? 0), Int(bounds["Height"] ?? 0))
    }
}
