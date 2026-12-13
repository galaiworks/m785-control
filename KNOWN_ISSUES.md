# M785 Control 既知の問題（Known Issues）

> `0.3.2 (10)` は公開準備中であり、完成バイナリは未配布です。現在の制約・未確認事項・Mac App Store 向けの審査ギャップをまとめています。

## ポインター感度設定の挙動と未検証事項

- **感度係数であり厳密な移動距離倍率ではない**: ポインター設定（`0.10`〜`2.00`、`0.05` 刻み）は、公開 IOKit 経由で対象デバイスの `HIDMouseAcceleration` を変更する感度係数です。画面上の移動距離が数値どおりの厳密な倍率になるわけではありません（プロダクションコードでは `CGWarp` や座標書き換えを使用していません）。
- **上げる側（`2.00`）の上限飽和**: 検証用 Mac では、`0.10` で OS 側のポインター加速設定が下がること、`1.00` で元値へ戻り復旧記録が空になること、他デバイスの設定が保持されることを確認しています。一方で、`2.00` は検証用 Mac の標準曲線において上限に飽和し、`1.00` を超えて速くならない挙動が確認されました。これは検証用 Mac とその曲線の結果であり、macOS 全体の上限と断定するものではありません。
- **操作感・別 Mac 検証は未完**: 下げる側（`0.10` など）の利用者本人による速度感・クリック位置の確認は回答待ちであり、別 Mac での実機検証も未完です。
- **カーソル拡大との関係**: 過去に報告されたカーソル拡大現象との因果関係は未確定です。本アプリには macOS のカーソルサイズ設定を変更する処理はありません。
- **復元保証の範囲と非対応モード**: 正常終了・停止・スリープ時や `1.00` 指定時には、対象デバイス・元値・自アプリの適用値の一致を確認したうえで元値復元を試行します。ただし、強制終了や他アプリ・OS 側設定変更との競合時まで含めた無条件の復元は保証しません（失敗・競合時はエラー通知と有界の復旧ジャーナル `pointer-recovery.json` へ記録します）。元の設定が 0 以下・リニア・未知のモードの場合はポインター調整のみ非対応エラーとなり、ボタン割り当ての常駐自体は停止しません。

## 署名・公証・新ソース一式の検証状況

- 新しいソース一式（`0.3.2 (10)`）自身については、自己検証（Root）・独立検証（Checker）の双方により、153 テスト全件合格（失敗 0 件）、strict な Swift + C の `release` ビルド、8 言語・各 344 キーの整合性検証、および C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了済みです（既存候補では Developer ID 署名・Hardened Runtime・セキュアタイムスタンプの検証も確認済みです）。
- ただし、これらは Apple 公証・別 Mac での検証・実機での物理受入・Mac App Store 審査・GitHub 公開の完了を意味するものではありません。
- Apple 公証は未送信・未承認であり、公証チケットの添付（staple）および Gatekeeper の公証通過確認も未完です。公証提出用の入力 ZIP は最終配布物ではありません。別 Mac での初回導入検証も未完のため、完成バイナリは未配布です。

## Mac App Store 向け対応の未検証・審査ギャップ

Mac App Store での無料（Free）公開を目標としていますが、現在のビルドは App Sandbox 無しの Developer ID 配布専用であり、App Store 提出用ではありません（詳細は [DISTRIBUTION.md](./DISTRIBUTION.md)）。

- **App Sandbox 必須要件**: App Store Review Guidelines 2.4.5(i) により App Sandbox が必須となります。
- **未検証の技術要素**: 現行のアクセシビリティ信頼確認ゲート、2 権限（アクセシビリティ／入力監視）の許可フロー、`CGEvent` の session `defaultTap` およびイベント送信、公開 IOKit 経由のネイティブ HID ポインター設定、App Sandbox コンテナ内での設定保存・自動起動の仕組みが Mac App Store 環境でそのまま動作・承認されるかは未検証です。
- **未文書化の送信元フィールドの使用**: 対象デバイス識別の `SenderIDReader` が未文書化の送信元フィールド `CGEventField(rawValue: 87)` を使用しているため、App Store の公開 API 要件への適合が未確認であり、将来の互換性上の懸念もあります（プライベートシンボルやプライベート API と断定するものではなく、すべての `CGEvent` 利用が不可能であると断定するものでもありません）。
- **現時点の立場**: これらについては別候補での検証および Apple への照会が必要であり、現時点で同機能での Mac App Store 対応可能・審査合格とは断定しません。また、機能削減版の方針を勝手に確定しません。

## 対応外・未検証環境

- Intel Mac、Windows、USB 受信機接続、UGREEN M785DR 以外のマウスは未検証・非保証です。

## English Summary

- `0.3.2 (10)` is in preparation for release and prebuilt binaries are not yet distributed.
- **Pointer sensitivity (`0.10`–`2.00`, step `0.05`)**: Uses a public IOKit sensitivity factor (no `CGWarp`/coordinate warping), not a strict distance multiplier. On the test Mac, `0.10` lowered OS acceleration, `1.00` restored the original value and cleared the recovery lease, and other devices were preserved, whereas `2.00` saturated at the test curve's ceiling (observed on this Mac/curve, not claimed as a macOS-wide ceiling). User confirmation of lower-speed feel/click precision and separate-Mac checks are pending. Any link to cursor enlargement is unconfirmed, and the app does not modify OS cursor size. Unconditional recovery after force-quit or external conflicts is not guaranteed; unsupported original modes error without stopping button remapping.
- **Signing, notarization, and export verification**: Both self-verification (Root) and independent verification (Checker) have completed checks on the new `0.3.2 (10)` export itself (153 tests / 0 failures, strict Swift + C release build, 8 languages / 344 keys, and C `-Wall`/`-Wextra`/`-Werror` syntax checks; the prior candidate also passed Developer ID / HR / timestamp verification). This does not complete notarization, separate-Mac checks, physical acceptance, Mac App Store readiness, or GitHub publication. Notarization is unsubmitted/unapproved (no staple, no notarized Gatekeeper pass), separate-Mac checks are pending, and a notarization input ZIP is not a final distribution artifact.
- **Mac App Store gaps**: Current builds have no App Sandbox and are not for Store submission. Guideline 2.4.5(i) requires App Sandbox, and current AX trust gate, 2-permission flow, `CGEvent` session `defaultTap`/posting, public IOKit native HID setter, container saving/app-launch, plus `SenderIDReader`'s use of the undocumented sender field `CGEventField(rawValue: 87)` (compliance with Store public API requirements is unverified and future compatibility is uncertain, without asserting it is a private symbol or that all `CGEvent` uses are private or impossible) require separate-candidate verification and Apple consultation. Store compatibility/approval is not claimed, and Intel/Windows/USB/other mice remain unverified.
