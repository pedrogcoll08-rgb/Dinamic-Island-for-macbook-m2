import AppKit
// Prueba del puente de avisos fuera de la app: imprime lo que detecta.  Uso: bridge_test (y mandar avisos con osascript)
let b = NotificationBridge()
b.onBanner = { x in print("AVISO", x.kind, "| app:", x.app, "| título:", x.title, "| texto:", x.body, "| aceptar:", x.accept != nil, "| rechazar:", x.decline != nil); fflush(stdout) }
b.onGone = { id in print("FUERA", id.prefix(8)); fflush(stdout) }
print("de confianza:", NotificationBridge.trusted)
b.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 22) { exit(0) }
RunLoop.main.run()
