import Foundation
import Darwin
import M785NativeHID

struct NativePointerState: Equatable {
    let index: Int64
    let linear: Bool
}
enum NativePointerError: Error { case unavailable, conflict, unsupported, writeFailed }

@MainActor protocol NativePointerTransport {
    func read(_ id: UInt64) throws -> NativePointerState?
    func write(_ id: UInt64, expected: Int64, desired: Int64) throws
}
/// 投稿試験などの既存unit testが、稼働中アプリの復旧ファイルや実OSへ触れない境界。
@MainActor struct UnavailablePointerTransport: NativePointerTransport {
    func read(_ id: UInt64) throws -> NativePointerState? { throw NativePointerError.unavailable }
    func write(_ id: UInt64, expected: Int64, desired: Int64) throws { throw NativePointerError.unavailable }
}
@MainActor struct SystemPointerTransport: NativePointerTransport {
    /// 公開C境界の失敗を成功や既定値へ読み替えない。
    func read(_ id: UInt64) throws -> NativePointerState? {
        var index: Int64 = 0; var linear: Int32 = 0
        let result = m785_pointer_read(id, &index, &linear)
        if result == 1 { return nil }
        guard result == 0 else { throw NativePointerError.unavailable }
        return .init(index: index, linear: linear != 0)
    }
    func write(_ id: UInt64, expected: Int64, desired: Int64) throws {
        let result = m785_pointer_compare_set(id, expected, desired)
        if result == 4 { throw NativePointerError.conflict }
        guard result == 0 else { throw NativePointerError.writeFailed }
    }
}

/// OS側の対象serviceだけの感度を変更し、移動イベントと実座標は書き換えない。
@MainActor final class NativePointerController {
    struct Lease: Codable, Equatable {
        let id: UInt64
        let original: Int64
        var applied: Int64
        var previous: Int64? = nil
    }
    private struct Recovery: Codable { let version: Int; let bootID: String; let leases: [Lease] }
    private let transport: any NativePointerTransport
    private let journalURL: URL
    private var leases: [UInt64: Lease] = [:]
    private var blocked: Set<UInt64> = []
    private var journalInvalid = false
    private(set) var hasFailure = false
    private let bootID: String
    var onMessage: ((String) -> Void)?
    private static let maximum = Int64(20 * 65536)

    init(transport: any NativePointerTransport = SystemPointerTransport(), journalURL: URL? = nil, bootID: String? = nil) {
        self.transport = transport
        self.journalURL = journalURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("M785Control/pointer-recovery.json")
        self.bootID = bootID ?? Self.currentBootID() ?? ""
        if self.bootID.isEmpty { journalInvalid = true; return }
        do {
            if FileManager.default.fileExists(atPath: self.journalURL.path) {
                let data = try Self.readRecovery(self.journalURL)
                let recovery = try JSONDecoder().decode(Recovery.self, from: data)
                guard recovery.version == 1 else { throw NativePointerError.unavailable }
                // RegistryIDは同じboot内でだけ照合し、旧bootの原値を別機器へ移植しない。
                guard recovery.bootID == self.bootID else { return }
                let saved = recovery.leases
                guard saved.count <= 4, Set(saved.map(\.id)).count == saved.count,
                      saved.allSatisfy({ $0.id != 0 && $0.original > 0 && $0.original <= Self.maximum && $0.applied > 0 && $0.applied <= Self.maximum && ($0.previous.map { $0 > 0 && $0 <= Self.maximum } ?? true) }) else {
                    throw NativePointerError.unavailable
                }
                leases = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
            }
        } catch { journalInvalid = true }
    }

    /// 再起動後の未復旧記録も、同じIDと自分の最終値が一致する場合だけ戻す。
    func restoreAll() {
        for id in leases.keys.sorted() { restore(id) }
    }

    /// 設定・接続・前面アプリの変更時だけ呼ぶ。callback内の毎移動IPCを作らない。
    func update(ids: Set<UInt64>, gain: Double, enabled: Bool, explicit: Bool = false) {
        if explicit { blocked.removeAll(); hasFailure = journalInvalid }
        guard !journalInvalid else { failure(); return }
        for id in leases.keys.filter({ !ids.contains($0) }).sorted() { restore(id) }
        guard enabled, gain != 1 else { restoreAll(); if leases.isEmpty { hasFailure = journalInvalid }; return }
        guard gain.isFinite, (0.10...2.0).contains(gain), ids.count <= 4 else { restoreAll(); failure(); return }
        for id in ids.sorted() where !blocked.contains(id) { apply(id, gain: gain) }
    }

    /// 係数は追従速度indexに掛ける。既存のindexへ重ね掛けしない。
    private func apply(_ id: UInt64, gain: Double) {
        do {
            guard let state = try transport.read(id) else { return }
            guard !state.linear, state.index >= 0 else { throw NativePointerError.unsupported }
            let existing = leases[id]
            let original = existing?.original ?? state.index
            guard original > 0, original <= Self.maximum else { throw NativePointerError.unsupported }
            let expected = existing?.applied ?? original
            guard state.index == expected else { throw NativePointerError.conflict }
            let raw = Double(original) * gain
            guard raw.isFinite, raw >= 0, raw <= Double(Self.maximum) else { throw NativePointerError.unsupported }
            let desired = Int64(raw.rounded())
            guard desired > 0 else { throw NativePointerError.unsupported }
            if desired == expected { return }
            let lease = Lease(id: id, original: original, applied: desired, previous: expected)
            var next = leases; next[id] = lease
            // 原値を先に原子保存できなければOSへ書き込まない。
            try save(next)
            try transport.write(id, expected: expected, desired: desired)
            guard try transport.read(id) == NativePointerState(index: desired, linear: false) else { throw NativePointerError.writeFailed }
            hasFailure = journalInvalid || !blocked.isEmpty
            onMessage?("ポインター速度を適用しました。")
        } catch {
            // 部分書込を含む失敗は、記録した自分の値と一致した場合だけ復旧する。
            restore(id)
            blocked.insert(id)
            failure()
        }
    }

    /// 外部設定との競合時に元の値を押し付けず、復旧記録を残して通知する。
    private func restore(_ id: UInt64) {
        guard !blocked.contains(id) else { return }
        guard let lease = leases[id] else { return }
        do {
            if let state = try transport.read(id) {
                guard !state.linear else { throw NativePointerError.conflict }
                if state.index != lease.original {
                    guard state.index == lease.applied || state.index == lease.previous else { throw NativePointerError.conflict }
                    try transport.write(id, expected: state.index, desired: lease.original)
                    guard try transport.read(id) == NativePointerState(index: lease.original, linear: false) else { throw NativePointerError.writeFailed }
                }
            }
            var next = leases; next.removeValue(forKey: id)
            try save(next)
            onMessage?("ポインター速度を元に戻しました。")
        } catch { blocked.insert(id); failure() }
    }

    /// 復旧記録は最大4台・4096bytes、単一ファイルに上書きして保持量を固定する。
    private func save(_ next: [UInt64: Lease]) throws {
        guard next.count <= 4 else { throw NativePointerError.unavailable }
        let data = try JSONEncoder().encode(Recovery(version: 1, bootID: bootID, leases: next.values.sorted { $0.id < $1.id }))
        guard data.count <= 4096 else { throw NativePointerError.unavailable }
        try FileManager.default.createDirectory(at: journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: journalURL, options: .atomic)
        leases = next
    }
    private func failure() { hasFailure = true; onMessage?("ポインター速度を適用できませんでした。設定または競合を確認してください。") }
    /// 通常ファイルだけを4097bytesまで読み、巨大ファイルやFIFOで起動を止めない。
    private static func readRecovery(_ url: URL) throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw NativePointerError.unavailable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, UInt32(info.st_mode) & UInt32(S_IFMT) == UInt32(S_IFREG) else {
            throw NativePointerError.unavailable
        }
        let data = try handle.read(upToCount: 4097) ?? Data()
        guard data.count <= 4096 else { throw NativePointerError.unavailable }
        return data
    }
    /// OSのboot UUIDを取得し、PIDや可変時刻をboot識別子に代用しない。
    private static func currentBootID() -> String? {
        var length = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &length, nil, 0) == 0, (2...128).contains(length) else { return nil }
        var value = [CChar](repeating: 0, count: length)
        guard sysctlbyname("kern.bootsessionuuid", &value, &length, nil, 0) == 0 else { return nil }
        return String(decoding: value.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
