import AppKit

/// Medidas reales del notch de la pantalla integrada (MacBook Air M2: 179 × 32 pt).
struct NotchInfo: Equatable {
    var screenID: CGDirectDisplayID
    var width: CGFloat
    var height: CGFloat
}

enum NotchGeometry {
    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }
    static func displayID(_ s: NSScreen) -> CGDirectDisplayID {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    /// La pantalla con notch (si la tapa está cerrada con monitor externo, no hay ninguna).
    static func find() -> (NSScreen, NotchInfo)? {
        for s in NSScreen.screens where s.safeAreaInsets.top > 0 {
            let l = s.auxiliaryTopLeftArea?.width ?? 0, r = s.auxiliaryTopRightArea?.width ?? 0
            let w = (l > 0 && r > 0) ? s.frame.width - l - r : 179
            return (s, NotchInfo(screenID: displayID(s), width: w, height: s.safeAreaInsets.top))
        }
        return nil
    }
}
