// window list            the app's windows: id x y width height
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
