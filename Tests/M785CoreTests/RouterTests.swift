import XCTest
@testable import M785Core

final class RouterTests: XCTestCase {
    /// 接続中の対象IDだけを処理し、未知の機器や自作イベントを巻き込まない。
    func testExactTargetIdentityAndFailOpen() {
        let router = DeviceEventRouter(targetServiceIDs: [42])
        XCTAssertEqual(router.route(senderID: 42, isSelfGenerated: false), .handle)
        XCTAssertEqual(router.route(senderID: 43, isSelfGenerated: false), .passThrough(.unknownSender))
        XCTAssertEqual(router.route(senderID: nil, isSelfGenerated: false), .passThrough(.senderUnavailable))
        XCTAssertEqual(router.route(senderID: 0, isSelfGenerated: false), .passThrough(.senderZero))
        XCTAssertEqual(router.route(senderID: 42, isSelfGenerated: true), .passThrough(.selfGenerated))
        XCTAssertEqual(DeviceEventRouter().route(senderID: 42, isSelfGenerated: false), .passThrough(.noTargetDevice))
    }
    /// 再接続でサービス番号が変わると、旧サービスは変換しない。
    func testReconnectAndDecisionPriority() {
        var router = DeviceEventRouter(targetServiceIDs: [42, 43])
        XCTAssertEqual(router.route(senderID: 43, isSelfGenerated: false), .handle)
        router.targetServiceIDs = [99]
        XCTAssertEqual(router.route(senderID: 42, isSelfGenerated: false), .passThrough(.unknownSender))
        XCTAssertEqual(router.route(senderID: 99, isSelfGenerated: false), .handle)
        XCTAssertEqual(router.route(senderID: nil, isSelfGenerated: true), .passThrough(.selfGenerated))
        router.targetServiceIDs = []
        XCTAssertEqual(router.route(senderID: 0, isSelfGenerated: false), .passThrough(.noTargetDevice))
    }
}
