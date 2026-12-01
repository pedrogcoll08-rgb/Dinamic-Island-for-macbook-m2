import CoreGraphics
import Foundation
// Uso: mouse_to X Y  (coordenadas de pantalla, origen arriba-izquierda). Prueba de la isla.
let a = CommandLine.arguments
CGWarpMouseCursorPosition(CGPoint(x: Double(a[1])!, y: Double(a[2])!))
// CGWarp no genera eventos de movimiento: se manda uno para que la isla lo vea
if let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: Double(a[1])!, y: Double(a[2])!), mouseButton: .left) { e.post(tap: .cghidEventTap) }
