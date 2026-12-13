# M785 Control 既知の問題（Known Issues）

> `0.3.3 (11)` 先行版（`v0.3.3-preview.1`）の制約・未検証事項・署名／公証状況・Mac App Store 向けの調査事項をまとめています。

## ポインター感度設定の挙動と制約

- **感度係数であり厳密な移動距離倍率ではない**: ポインター設定（`0.10`〜`2.00`、`0.05` 刻み）は、公開 IOKit 経由で対象デバイスのポインター加速設定を変更する OS 側の感度係数です。画面上の移動距離が数値どおりの厳密な倍率になるわけではありません（座標の強制書き換えは使用していません）。
- **上げる側（`2.00`）が上限に飽和する環境あり**: 実機（Apple シリコン Mac + UGREEN M785DR）では、`0.10` での低速化およびクリック位置のずれ・引っ掛かりがないこと、`1.00` での元値復元と復旧記録の解消、他デバイス設定の保持を確認済みです。一方、検証用 Mac の標準曲線では `2.00` が上限に飽和し、`1.00` を超えて速くならない挙動が確認されました。環境や加速曲線によって異なる可能性があり、macOS 全体の上限と断定するものではありません。
- **カーソル拡大との関係**: 過去に報告されたカーソル拡大現象との因果関係は未確定です。本アプリには macOS のカーソルサイズ設定を変更する処理はありません。
- **復元保証の範囲と非対応モード**: `1.00` 指定時や正常終了・停止・スリープ時には、対象デバイス・元値・自アプリの適用値の一致を確認したうえで元値復元を試行します。ただし、強制終了や他アプリ・OS 設定変更との競合時まで含めた無条件の復元は保証しません（失敗・競合時はエラー通知と有界の復旧ジャーナル `pointer-recovery.json` へ記録します）。元の設定が 0 以下・リニア・未知のモードの場合はポインター調整のみ非対応エラーとなり、ボタン割り当ての常駐自体は停止しません。

## 先行版での未検証範囲・非対応環境

- **実機確認は 1 台のみ**: 動作確認と実機受入は Apple シリコン Mac（macOS 14 以降）＋ UGREEN M785DR（Bluetooth 接続）の実機 1 台のみで行っています。
- **未検証の実機シナリオ**: 別 Mac での初回導入・動作検証、実際のログアウト・再起動をまたぐ動作、およびスリープ復帰をまたぐ実機検証は未検証です。
- **対象外・非保証**: Intel Mac、Windows、USB 受信機接続、UGREEN M785DR 以外のマウスは未検証・非保証です。

## 署名・公証・配布パッケージの確認状況

- `0.3.3 (11)` では自動テスト全 160 件合格（失敗 0 件）＋独立追加テスト 3 件合格、strict な Swift + C の Release ビルド、8 言語・各 344 キー（カバレッジ 334 キー）検証、C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了しています。
- `.app` 本体および配布用 DMG の双方について、Developer ID 署名・Hardened Runtime・セキュアタイムスタンプに加え、Apple 公証承認（Accepted・issues なし）・チケット添付（staple）・strict 署名検証・Gatekeeper 通過確認まで完了しています。
- 配布用 ZIP は公証入力 ZIP を流用せず staple 済み `.app` から作成して全ファイル SHA・実行権限（`0755`）・MIT 同梱を確認済み、配布用 DMG も読み取り専用構成・内容一致・マウント解除まで確認済みです。署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先は [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1)（`galaiworks/m785-control`）です。

## Mac App Store 向けの未検証・調査事項

Mac App Store での無料（Free）公開を目標としていますが、現在は未提出・未公開です。現行ビルドは App Sandbox 無しの Developer ID 配布専用であり、そのまま提出できません（詳細は [DISTRIBUTION.md](./DISTRIBUTION.md)）。

- **App Sandbox と公開 API 互換性**: App Store Review Guidelines 2.4.5(i) により App Sandbox が必須となるため、現行の 2 権限フロー（アクセシビリティ／入力監視）、アクセシビリティ信頼確認ゲート、`CGEvent` の `defaultTap`／イベント送信、対象デバイス識別の `SenderIDReader` が使う未文書化フィールド `CGEventField(rawValue: 87)`、公開 IOKit 経由のネイティブ HID ポインター設定、App Sandbox コンテナ内での設定保存・自動起動の互換性を調査中です。
- **現時点の立場**: これらについては別候補での検証および Apple への照会が必要です。現時点で公開 API 違反や全 `CGEvent` 不可、あるいは審査合格のいずれも断定せず、機能を勝手に削減する方針も確定しません。

## English Summary

- Known issues and current limits for `0.3.3 (11)` preview (`v0.3.3-preview.1`).
- **Pointer sensitivity (`0.10`–`2.00`, step `0.05`)**: Uses a public IOKit OS sensitivity factor (no coordinate warping), not a strict distance multiplier. Single-Mac testing confirmed `0.10` slowdown without offset/stutter, `1.00` restore, and preservation of other devices, while `2.00` saturated at the test Mac's curve ceiling (not claimed as a macOS-wide limit). Any link to cursor enlargement is unconfirmed (the app does not alter OS cursor size). Unconditional recovery after force-quit or external conflicts is not guaranteed; unsupported modes error without stopping button remapping.
- **Unverified environments**: Verified on one Apple Silicon Mac (macOS 14+) with UGREEN M785DR over Bluetooth only. Separate-Mac install/use, real logout/reboot, and real sleep/wake remain unverified; Intel, Windows, USB receivers, and other mice are unverified/unsupported.
- **Signing, notarization & packaging**: 160 tests (0 failures) + 3 independent tests, strict Swift + C release build, 8 languages (344 keys / 334 coverage), C strict syntax, Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper pass for both `.app` and distribution DMG, plus ZIP SHA/`0755`/MIT checks and read-only DMG content/unmount checks are complete. The `galaiworks/m785-control` release page provides the signed/notarized DMG/ZIP packages and MIT source.
- **Mac App Store**: Unsubmitted/unpublished; current unsandboxed Developer ID builds cannot be submitted, and App Sandbox / public API compatibility (including `CGEventField(rawValue: 87)`, permissions, `CGEvent`, and IOKit) is under investigation without dropping features.
