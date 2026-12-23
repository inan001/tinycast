import AVFoundation
import AppKit
import Carbon.HIToolbox
import Foundation
import Testing

@testable import Tinycast

@Suite("Camera")
struct CameraTests {
    @Test @MainActor func keepOpenAfterCaptureDefaultsToFalse() throws {
        let preferences = try ScratchDefaults("camera-default")
        let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        #expect(!settings.cameraKeepOpenAfterCapture)
    }

    @Test @MainActor func toggleKeepOpenAfterCapturePersistsPreference() throws {
        let harness = try CameraHarness(name: "camera-toggle")
        #expect(!harness.coordinator.keepOpenAfterCapture)
        harness.coordinator.toggleKeepOpenAfterCapture()
        #expect(harness.coordinator.keepOpenAfterCapture)
        let reloaded = AppSettings(defaults: harness.defaults.defaults, domain: harness.defaults.name)
        #expect(reloaded.cameraKeepOpenAfterCapture)
    }

    @Test @MainActor func takePhotoClosesAndStopsSessionByDefault() async throws {
        let harness = try CameraHarness(name: "camera-single-shot")
        let shot = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
        harness.session.photos = [shot]

        await harness.coordinator.show()
        #expect(harness.coordinator.isOpen)
        #expect(harness.openCount == 1)

        await harness.coordinator.captureAndCopyPhoto()

        #expect(!harness.coordinator.isOpen)
        #expect(harness.closeCount == 1)
        #expect(harness.session.stopCount == 1)
        #expect(harness.coordinator.shutterFlashToken == 0)
        #expect(harness.pasteboard.data(forType: .png) == shot)
        #expect(harness.messages.count == 1)
        #expect(harness.messages.first?.tone == .success)
    }

    @Test @MainActor func takePhotoKeepsPreviewOpenForConsecutiveShots() async throws {
        let harness = try CameraHarness(name: "camera-multi-shot")
        let first = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
        let second = Data([0x89, 0x50, 0x4E, 0x47, 0x02])
        harness.session.photos = [first, second]
        harness.settings.cameraKeepOpenAfterCapture = true

        await harness.coordinator.show()
        await harness.coordinator.captureAndCopyPhoto()

        #expect(harness.coordinator.isOpen)
        #expect(harness.closeCount == 0)
        #expect(harness.session.stopCount == 0)
        #expect(harness.coordinator.shutterFlashToken == 1)
        #expect(harness.pasteboard.data(forType: .png) == first)

        await harness.coordinator.captureAndCopyPhoto()

        #expect(harness.coordinator.isOpen)
        #expect(harness.closeCount == 0)
        #expect(harness.session.stopCount == 0)
        #expect(harness.coordinator.shutterFlashToken == 2)
        #expect(harness.pasteboard.data(forType: .png) == second)
        #expect(harness.messages.count == 2)
        #expect(harness.messages.allSatisfy { $0.tone == .success })

        harness.coordinator.close()
        #expect(!harness.coordinator.isOpen)
        #expect(harness.closeCount == 1)
        #expect(harness.session.stopCount == 1)
    }

    @Test @MainActor func failedCaptureInKeepOpenModeKeepsPreviewOpenWithoutFlashing() async throws {
        let harness = try CameraHarness(name: "camera-failed-shot")
        harness.session.photos = [nil]
        harness.settings.cameraKeepOpenAfterCapture = true

        await harness.coordinator.show()
        await harness.coordinator.captureAndCopyPhoto()

        #expect(harness.coordinator.isOpen)
        #expect(harness.closeCount == 0)
        #expect(harness.session.stopCount == 0)
        #expect(harness.coordinator.shutterFlashToken == 0)
        #expect(harness.pasteboard.data(forType: .png) == nil)
        #expect(harness.messages.count == 1)
        #expect(harness.messages.first?.tone == .danger)
    }

    @Test(arguments: [
        (kVK_Escape, NSEvent.ModifierFlags(), CameraPanel.Action.cancel),
        (kVK_Return, NSEvent.ModifierFlags(), CameraPanel.Action.primary),
        (kVK_ANSI_KeypadEnter, NSEvent.ModifierFlags(), CameraPanel.Action.primary),
        (kVK_ANSI_K, NSEvent.ModifierFlags([.command, .shift]), CameraPanel.Action.toggleKeepOpen),
        (kVK_ANSI_K, NSEvent.ModifierFlags(), nil),
        (kVK_ANSI_K, NSEvent.ModifierFlags.command, nil)
    ])
    @MainActor func panelKeyRoutingMapsShortcuts(
        _ keyCode: Int, _ modifiers: NSEvent.ModifierFlags, _ expected: CameraPanel.Action?
    ) {
        #expect(CameraPanel.action(keyCode: keyCode, modifiers: modifiers) == expected)
    }

    @Test func windowGeometryPersistsPerBundleIdentifier() throws {
        let defaults = try ScratchDefaults("camera-geometry")
        let releaseID = "com.abueammar.tinycast"
        let devID = "com.abueammar.tinycast.dev"

        #expect(
            CameraWindowGeometry.storageKey(bundleIdentifier: releaseID)
                != CameraWindowGeometry.storageKey(bundleIdentifier: devID))

        let saved = CGSize(width: 960, height: 600)
        CameraWindowGeometry.saveSize(saved, in: defaults.defaults, bundleIdentifier: devID)

        #expect(
            CameraWindowGeometry.persistedSize(in: defaults.defaults, bundleIdentifier: devID)
                == saved)
        #expect(
            CameraWindowGeometry.persistedSize(in: defaults.defaults, bundleIdentifier: releaseID)
                == nil)

        CameraWindowGeometry.saveSize(.zero, in: defaults.defaults, bundleIdentifier: releaseID)
        #expect(
            CameraWindowGeometry.persistedSize(in: defaults.defaults, bundleIdentifier: releaseID)
                == nil)
    }

    @Test func windowGeometryClampsToMinimumAndVisibleFrame() {
        let defaultSize = CGSize(width: 800, height: 502)
        let minimumSize = CGSize(width: 560, height: 367)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)

        #expect(
            CameraWindowGeometry.resolvedSize(
                stored: nil, defaultSize: defaultSize, minimumSize: minimumSize, in: visible)
                == defaultSize)
        #expect(
            CameraWindowGeometry.resolvedSize(
                stored: CGSize(width: 300, height: 200), defaultSize: defaultSize,
                minimumSize: minimumSize, in: visible) == minimumSize)
        #expect(
            CameraWindowGeometry.resolvedSize(
                stored: CGSize(width: 2400, height: 1400), defaultSize: defaultSize,
                minimumSize: minimumSize, in: visible) == visible.size)
    }

    @Test func windowGeometryCentersAndClampsOriginInsideVisibleFrame() {
        let visible = CGRect(x: 100, y: 50, width: 1000, height: 700)
        let size = CGSize(width: 800, height: 500)
        let origin = CameraWindowGeometry.centeredOrigin(for: size, in: visible)
        #expect(origin.x == 200)
        #expect(origin.y >= visible.minY)
        #expect(origin.y + size.height <= visible.maxY)
    }

    @Test @MainActor func coordinatorSavesWindowSizeUnderBundleIdentifier() throws {
        let harness = try CameraHarness(name: "camera-save-size")
        let resized = CGSize(width: 920, height: 570)
        harness.coordinator.saveWindowSize(resized)
        #expect(
            CameraWindowGeometry.persistedSize(
                in: harness.defaults.defaults, bundleIdentifier: harness.bundleID) == resized)
    }
}

@MainActor
private final class FakeCameraSession: CameraCaptureControlling {
    var hasMultipleDevices = false
    var photos: [Data?] = []
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var capturedMirrored: [Bool] = []
    private let captureSession = AVCaptureSession()

    func start() async -> CameraSession.Feed {
        startCount += 1
        return .live(captureSession)
    }

    func stop() {
        stopCount += 1
    }

    func switchToNextDevice() async {}

    func capturePhoto(mirrored: Bool) async -> Data? {
        capturedMirrored.append(mirrored)
        guard !photos.isEmpty else { return nil }
        return photos.removeFirst()
    }
}

@MainActor
private final class CameraHarness {
    let defaults: ScratchDefaults
    let settings: AppSettings
    let pasteboard: NSPasteboard
    let session = FakeCameraSession()
    let bundleID: String
    private(set) var openCount = 0
    private(set) var focusCount = 0
    private(set) var closeCount = 0
    private(set) var messages: [(text: String, tone: DialogTone)] = []
    private(set) lazy var coordinator = CameraCoordinator(
        session: session,
        settings: settings,
        defaults: defaults.defaults,
        bundleIdentifier: bundleID,
        pasteboard: pasteboard,
        showMessage: { [weak self] text, tone in self?.messages.append((text, tone)) },
        surface: CameraCoordinator.Surface(
            open: { [weak self] in self?.openCount += 1 },
            focus: { [weak self] in self?.focusCount += 1 },
            close: { [weak self] completion in
                self?.closeCount += 1
                completion()
            }))

    init(name: String) throws {
        defaults = try ScratchDefaults(name)
        settings = AppSettings(defaults: defaults.defaults, domain: defaults.name)
        pasteboard = NSPasteboard.withUniqueName()
        bundleID = "com.abueammar.tinycast.test.\(name)"
    }
}
