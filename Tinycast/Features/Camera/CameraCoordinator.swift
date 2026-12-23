import AppKit
import SwiftUI

/// Owns the standalone camera surface: one panel at a time, and the camera stops with it.
@MainActor
@Observable
final class CameraCoordinator {
    struct Surface {
        var open: () -> Void
        var focus: () -> Void
        var close: (@escaping @MainActor () -> Void) -> Void
    }

    private(set) var feed: CameraSession.Feed = .noCamera
    private(set) var canSwitchCamera = false
    private(set) var shutterFlashToken = 0
    private(set) var isOpen = false
    /// Remembered for the launch, so reopening the command keeps the framing you were happy with.
    var mirrored = true

    var keepOpenAfterCapture: Bool { settings.cameraKeepOpenAfterCapture }

    @ObservationIgnored private let session: any CameraCaptureControlling
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bundleIdentifier: String?
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private let showMessage: (String, DialogTone) -> Void
    @ObservationIgnored private var surface: Surface?
    @ObservationIgnored private var panel: CameraPanel?
    /// Held across the camera warm-up too, so a chord repeating into it cannot stack panels.
    @ObservationIgnored private var opening = false
    @ObservationIgnored private var capturing = false
    @ObservationIgnored private var presentationToken = 0

    convenience init(core: AppCore) {
        self.init(
            session: CameraSession(.capture),
            settings: core.settings,
            defaults: .standard,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            pasteboard: .general,
            showMessage: { [weak core] message, tone in core?.showMessage(message, tone: tone) })
    }

    init(
        session: any CameraCaptureControlling,
        settings: AppSettings,
        defaults: UserDefaults,
        bundleIdentifier: String?,
        pasteboard: NSPasteboard,
        showMessage: @escaping (String, DialogTone) -> Void,
        surface: Surface? = nil
    ) {
        self.session = session
        self.settings = settings
        self.defaults = defaults
        self.bundleIdentifier = bundleIdentifier
        self.pasteboard = pasteboard
        self.showMessage = showMessage
        self.surface = surface
    }

    /// The camera settles first: a panel over a starting session shows a black stage.
    func show() async {
        // A panel system UI left without key takes it back, so ↵ and Esc reach it again.
        if isOpen {
            activeSurface.focus()
            return
        }
        guard !opening else { return }
        opening = true
        defer { opening = false }
        feed = await session.start()
        canSwitchCamera = session.hasMultipleDevices
        presentationToken += 1
        isOpen = true
        activeSurface.open()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        // The camera goes with the panel, not before it: tearing it down mid-close blanks the feed.
        activeSurface.close { [weak self] in
            // Unless a panel raised inside the close already owns the camera.
            guard let self, !opening, !isOpen else { return }
            session.stop()
        }
    }

    func switchCamera() {
        Task { await session.switchToNextDevice() }
    }

    func toggleKeepOpenAfterCapture() {
        settings.cameraKeepOpenAfterCapture.toggle()
    }

    /// Closes after a shot by default, or stays live when keep-open multi-shot mode is enabled.
    func takePhoto() {
        Task { await captureAndCopyPhoto() }
    }

    func captureAndCopyPhoto() async {
        guard case .live = feed, isOpen, !capturing else { return }
        capturing = true
        defer { capturing = false }
        let mirrored = mirrored
        let token = presentationToken
        let keepOpen = keepOpenAfterCapture
        let png = await session.capturePhoto(mirrored: mirrored)
        if !keepOpen, isOpen, presentationToken == token { close() }
        guard let png else {
            showMessage(String(localized: "Couldn't take the photo"), .danger)
            return
        }
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if keepOpen, isOpen, presentationToken == token { shutterFlashToken += 1 }
        showMessage(String(localized: "Photo copied"), .success)
    }

    func saveWindowSize(_ size: CGSize) {
        CameraWindowGeometry.saveSize(size, in: defaults, bundleIdentifier: bundleIdentifier)
    }

    private var activeSurface: Surface {
        if let surface { return surface }
        let built = Surface(
            open: { [weak self] in self?.presentPanel() },
            focus: { [weak self] in self?.panel?.makeKey() },
            close: { [weak self] completion in
                guard let self, let closing = panel else {
                    completion()
                    return
                }
                panel = nil
                closing.onAction = nil
                closing.onResize = nil
                closing.orderOutAnimated(then: completion)
            })
        surface = built
        return built
    }

    private func presentPanel() {
        let hosting = NSHostingView(rootView: CameraView(coordinator: self).motionScope())
        let fitted = hosting.fittingSize
        let footerHeight = max(0, fitted.height - Theme.Size.cameraStage.height)
        let defaultSize = CGSize(
            width: Theme.Size.cameraStage.width,
            height: Theme.Size.cameraStage.height + footerHeight)
        let minimumSize = CGSize(
            width: Theme.Size.cameraStageMinimum.width,
            height: Theme.Size.cameraStageMinimum.height + footerHeight)
        let stored = CameraWindowGeometry.persistedSize(
            in: defaults, bundleIdentifier: bundleIdentifier)
        let size = CameraWindowGeometry.resolvedSize(
            stored: stored, defaultSize: defaultSize, minimumSize: minimumSize,
            in: NSScreen.underCursor?.visibleFrame)
        hosting.sizingOptions = []
        hosting.setFrameSize(size)
        let panel = CameraPanel(content: hosting, resizable: true, minimumSize: minimumSize)
        panel.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .primary: takePhoto()
            case .cancel: close()
            case .toggleKeepOpen: toggleKeepOpenAfterCapture()
            }
        }
        panel.onResize = { [weak self] newSize in self?.saveWindowSize(newSize) }
        self.panel = panel
        panel.centerOnCursorScreen()
        // Non-activating like the palette: key focus without pulling the user out of their app.
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }
}
