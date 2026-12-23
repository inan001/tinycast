import SwiftUI

struct CameraView: View {
    let coordinator: CameraCoordinator
    @State private var shutterOpacity: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            CameraStage(feed: coordinator.feed, mirrored: coordinator.mirrored)
                .frame(
                    minWidth: Theme.Size.cameraStageMinimum.width,
                    idealWidth: Theme.Size.cameraStage.width,
                    maxWidth: .infinity,
                    minHeight: Theme.Size.cameraStageMinimum.height,
                    idealHeight: Theme.Size.cameraStage.height,
                    maxHeight: .infinity)
                .overlay {
                    Color.white
                        .opacity(shutterOpacity)
                        .allowsHitTesting(false)
                }
                .onChange(of: coordinator.shutterFlashToken) {
                    shutterOpacity = 0.65
                    withAnimation(.easeOut(duration: Theme.Duration.cameraShutterFlash)) {
                        shutterOpacity = 0
                    }
                }
            footer
        }
        .frame(minWidth: Theme.Size.cameraStageMinimum.width)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
    }

    private var isLive: Bool {
        if case .live = coordinator.feed { return true }
        return false
    }

    private var footer: some View {
        HStack(spacing: Theme.Spacing.md) {
            if isLive {
                CameraButton(
                    title: String(localized: "Mirror"),
                    emphasis: coordinator.mirrored ? .primary : .secondary
                ) {
                    coordinator.mirrored.toggle()
                }
                if coordinator.canSwitchCamera {
                    CameraButton(title: String(localized: "Switch Camera"), emphasis: .secondary) {
                        coordinator.switchCamera()
                    }
                }
                CameraButton(
                    title: String(localized: "Keep Open"),
                    shortcut: "⌘⇧K",
                    emphasis: coordinator.keepOpenAfterCapture ? .primary : .secondary
                ) {
                    coordinator.toggleKeepOpenAfterCapture()
                }
            }
            Spacer(minLength: Theme.Spacing.md)
            CameraButton(title: String(localized: "Close"), shortcut: "esc", emphasis: .secondary) {
                coordinator.close()
            }
            if isLive {
                CameraButton(title: String(localized: "Take Photo"), shortcut: "↵") {
                    coordinator.takePhoto()
                }
            }
        }
        .padding(Theme.Spacing.xl)
    }
}
