import AppKit
import Carbon.HIToolbox

/// A camera surface's panel; keys go through `sendEvent`, so ↵ and Esc need no focused subview.
final class CameraPanel: NSPanel, AnimatedPanel, NSWindowDelegate {
    enum Action: Equatable {
        case primary
        case cancel
        case toggleKeepOpen
    }

    var onAction: ((Action) -> Void)?
    var onResize: ((NSSize) -> Void)?
    private let minimumContentSize: NSSize?
    private var clickMonitors: [Any] = []

    init(content: NSView, resizable: Bool = false, minimumSize: NSSize? = nil) {
        self.minimumContentSize = minimumSize
        var styleMask: NSWindow.StyleMask = [.borderless, .fullSizeContentView, .nonactivatingPanel]
        if resizable { styleMask.insert(.resizable) }
        super.init(
            contentRect: NSRect(origin: .zero, size: content.frame.size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        allowsToolTipsWhenApplicationIsInactive = true
        // Above the palette, below a dialog: a confirmation must still land on top of it.
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        followMotion()
        isReleasedWhenClosed = false
        isRestorable = false
        if let minimumSize { contentMinSize = minimumSize }
        delegate = self
        contentView = content
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, let onAction,
            let action = Self.action(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
        else {
            super.sendEvent(event)
            return
        }
        onAction(action)
    }

    static func action(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> Action? {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        switch keyCode {
        case kVK_Escape:
            return .cancel
        case kVK_Return, kVK_ANSI_KeypadEnter:
            return .primary
        case kVK_ANSI_K where flags == [.command, .shift]:
            return .toggleKeepOpen
        default:
            return nil
        }
    }

    /// `contentMinSize` alone leaks frames below it; AppKit takes whatever this returns verbatim.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let minimum = minimumContentSize else { return frameSize }
        return NSSize(
            width: max(frameSize.width, minimum.width),
            height: max(frameSize.height, minimum.height))
    }

    func windowDidResize(_ notification: Notification) {
        invalidateShadow()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        onResize?(frame.size)
    }

    override func becomeKey() {
        super.becomeKey()
        stopWatchingClicks()
    }

    /// Losing key is a click away, unless system UI took it: a menu-bar reframe keeps the feed.
    override func resignKey() {
        super.resignKey()
        guard let onAction else { return }
        if Self.systemUIIsUnderPointer { watchForClickAway() } else { onAction(.cancel) }
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        stopWatchingClicks()
    }

    /// With key already gone, a click away raises no further `resignKey`; only a monitor sees it.
    private func watchForClickAway() {
        guard clickMonitors.isEmpty else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let otherApps = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.clickedAway()
        }
        // The global monitor never sees this app's own windows.
        let thisApp = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            if event.window !== self { self?.clickedAway() }
            return event
        }
        clickMonitors = [otherApps, thisApp].compactMap { $0 }
    }

    private func clickedAway() {
        guard !Self.systemUIIsUnderPointer else { return }
        stopWatchingClicks()
        onAction?(.cancel)
    }

    private func stopWatchingClicks() {
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
    }

    /// The menu bar, everything it drops down and the Dock all sit at or above the Dock's level.
    private static var systemUIIsUnderPointer: Bool {
        let pointer = NSEvent.mouseLocation
        let number = NSWindow.windowNumber(at: pointer, belowWindowWithWindowNumber: 0)
        guard number > 0,
            let info = CGWindowListCopyWindowInfo(
                [.optionOnScreenAboveWindow, .optionIncludingWindow], CGWindowID(number))
                as? [[String: Any]],
            let window = info.first(where: { ($0[kCGWindowNumber as String] as? Int) == number }),
            let layer = window[kCGWindowLayer as String] as? Int
        else { return false }
        return layer >= Int(CGWindowLevelForKey(.dockWindow))
    }

    /// Optically centred on the screen under the cursor, the same lift a dialog takes.
    func centerOnCursorScreen() {
        guard let visible = NSScreen.underCursor?.visibleFrame else { return }
        setFrameOrigin(CameraWindowGeometry.centeredOrigin(for: frame.size, in: visible))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
