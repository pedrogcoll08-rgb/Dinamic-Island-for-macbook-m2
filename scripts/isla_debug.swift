import Foundation
// Uso: isla_debug expand:music | collapse | volume:0.6 | charging | bluetooth | track | done | drop | timer:5 ...
let cmd = CommandLine.arguments.dropFirst().first ?? "collapse"
DistributedNotificationCenter.default().postNotificationName(NSNotification.Name("com.isladinamica.debug"), object: nil, userInfo: ["cmd": cmd], deliverImmediately: true)
