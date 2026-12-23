import CoreGraphics
import Foundation

/// Pure sizing, clamping and per-bundle persistence for the resizable standalone camera panel.
enum CameraWindowGeometry {
    static let centerLift: CGFloat = 0.08
    private static let fallbackBundleIdentifier = "com.abueammar.tinycast"

    static func storageKey(bundleIdentifier: String?) -> String {
        let prefix = bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackBundleIdentifier
        return "\(prefix).cameraWindowSize"
    }

    static func persistedSize(in defaults: UserDefaults, bundleIdentifier: String?) -> CGSize? {
        let key = storageKey(bundleIdentifier: bundleIdentifier)
        guard let values = defaults.array(forKey: key) as? [NSNumber], values.count == 2 else {
            return nil
        }
        let width = values[0].doubleValue
        let height = values[1].doubleValue
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    static func saveSize(_ size: CGSize, in defaults: UserDefaults, bundleIdentifier: String?) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return
        }
        let key = storageKey(bundleIdentifier: bundleIdentifier)
        defaults.set([Double(size.width.rounded()), Double(size.height.rounded())], forKey: key)
    }

    static func resolvedSize(
        stored: CGSize?, defaultSize: CGSize, minimumSize: CGSize, in visibleFrame: CGRect?
    ) -> CGSize {
        let candidate = stored ?? defaultSize
        var width = max(candidate.width, minimumSize.width)
        var height = max(candidate.height, minimumSize.height)
        if let visibleFrame, visibleFrame.width > 0, visibleFrame.height > 0 {
            width = min(width, visibleFrame.width)
            height = min(height, visibleFrame.height)
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    static func centeredOrigin(
        for size: CGSize, in visibleFrame: CGRect, lift: CGFloat = centerLift
    ) -> CGPoint {
        let rawX = visibleFrame.midX - size.width / 2
        let rawY = visibleFrame.midY - size.height / 2 + visibleFrame.height * lift
        let maxX = max(visibleFrame.minX, visibleFrame.maxX - size.width)
        let maxY = max(visibleFrame.minY, visibleFrame.maxY - size.height)
        return CGPoint(
            x: min(max(rawX, visibleFrame.minX), maxX).rounded(),
            y: min(max(rawY, visibleFrame.minY), maxY).rounded())
    }
}
