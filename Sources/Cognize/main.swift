import AppKit
import SwiftUI

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // Retain the delegate for the process lifetime.
    objc_setAssociatedObject(app, "cognizeDelegate", delegate, .OBJC_ASSOCIATION_RETAIN)
    app.run()
}
