import Foundation

/// 試験の前提を値として分離し、権限や実入力を変更せず拒否条件を検査する。
struct ActionSelfTestEnvironment {
    var enabled = true
    var tapEnabled = true
    var connected = true
    var permissionsGranted = true
    var ownAppIsFront = true
    var running = true
    var heldCount = 0
    var isReady: Bool {
        enabled && tapEnabled && connected && permissionsGranted && ownAppIsFront && running && heldCount == 0
    }
}
