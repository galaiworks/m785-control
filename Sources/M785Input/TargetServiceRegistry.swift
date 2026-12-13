import Foundation
import IOKit
import M785Core

@MainActor final class TargetServiceRegistry {
    private var port: IONotificationPortRef?
    private var added: io_iterator_t = 0
    private var removed: io_iterator_t = 0
    var onChange: ((Set<UInt64>) -> Void)?
    private(set) var ids: Set<UInt64> = []
    private var otherDeviceIDs: Set<UInt64> = []

    /// マウスのサービスを開かず、列挙と接続/切断の通知だけを監視する。
    func start() {
        stop()
        if let port = IONotificationPortCreate(kIOMainPortDefault) {
            self.port = port
            if let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() {
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
            // 静的メソッドの変換は使わず、C境界を捕捉なしのクロージャへ設計し直す。
            let callback: IOServiceMatchingCallback = { context, iterator in
                guard let context else { return }
                MainActor.assumeIsolated {
                    let registry = Unmanaged<TargetServiceRegistry>.fromOpaque(context).takeUnretainedValue()
                    registry.drain(iterator)
                    registry.refresh()
                }
            }
            let context = Unmanaged.passUnretained(self).toOpaque()
            IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("AppleUserHIDEventService"), callback, context, &added)
            IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching("AppleUserHIDEventService"), callback, context, &removed)
            drain(added); drain(removed)
        }
        refresh()
    }
    func stop() {
        if added != 0 { IOObjectRelease(added); added = 0 }
        if removed != 0 { IOObjectRelease(removed); removed = 0 }
        if let port { IONotificationPortDestroy(port); self.port = nil }
        ids = []
        otherDeviceIDs = []
    }
    private func drain(_ iterator: io_iterator_t) {
        guard iterator != 0 else { return }
        while case let entry = IOIteratorNext(iterator), entry != 0 { IOObjectRelease(entry) }
    }
    /// 現在のRegistryで別製品と確認できた機器を、送信元不明の解放から区別する。
    func isKnownOtherDevice(_ id: UInt64?) -> Bool {
        guard let id, id != 0 else { return false }
        return otherDeviceIDs.contains(id)
    }
    /// 毎回VID/PID/Mouse Usageを照合し、再接続前のIDを残さない。
    func refresh() {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleUserHIDEventService"), &iterator) == KERN_SUCCESS else {
            otherDeviceIDs = []
            update([]); return
        }
        defer { IOObjectRelease(iterator) }
        var found: Set<UInt64> = []
        var others: Set<UInt64> = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            func integer(_ key: String) -> Int? {
                (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
            }
            let target = DeviceMatch.m785dr
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS, id != 0 else { continue }
            guard let vendor = integer("VendorID"), let product = integer("ProductID") else { continue }
            if vendor != target.vendorID || product != target.productID {
                others.insert(id)
            } else if integer("PrimaryUsagePage") == target.usagePage, integer("PrimaryUsage") == target.usage {
                found.insert(id)
            }
        }
        otherDeviceIDs = others
        update(found)
    }
    private func update(_ newIDs: Set<UInt64>) {
        guard newIDs != ids else { return }
        ids = newIDs
        onChange?(ids)
    }
}
