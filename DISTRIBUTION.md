# M785 Control 配布方針と公開状況

> `0.3.3 (11)` 先行版（`v0.3.3-preview.1`）の配布方針と検証状況です。GitHub（`galaiworks/m785-control`、MIT License・無料）での先行配布と、Mac App Store（無料・未提出）での公開の双方を目標としています。課金・広告・サブスクリプションはありません。`0.3.3 (11)` は `.app` 本体および配布用 DMG の双方で Apple 公証承認・staple・strict 署名検証・Gatekeeper 確認まで完了しており、Mac App Store は未提出・未公開のまま互換性を調査中です。

## 配布チャネルの違いと現在地

| 項目 | GitHub（ソース公開・外部配布） | Mac App Store（無料アプリ目標） |
|---|---|---|
| **価格・ライセンス** | 無料 / [MIT License（LICENSE）](./LICENSE) | 無料（Free）を目標（課金・広告・サブスクなし） |
| **対象・入手先** | 公開済みリポジトリ `galaiworks/m785-control`（旧先行版 `0.3.2` 公開済み）／ `0.3.3 (11)` 向け [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1)（署名・公証済み DMG / ZIP・MIT ソースの入手先） | Apple Developer Program 加入済み（未提出・未公開） |
| **現行ビルドの適合性** | ローカルビルドおよび Developer ID 配布向け | **不適合**（App Sandbox 無し・Developer ID 専用のため提出不可） |
| **現在の検証・公証状況** | `0.3.3 (11)` で自動テスト 160 件（失敗 0 件）＋独立追加 3 件・strict Release ビルド・8 言語各 344 キー（カバレッジ 334 キー）・C 構文チェック合格、実機 1 台でスクロール反転およびポインター `0.10` 受入済み。`.app` 本体および配布用 DMG の双方で Apple 公証承認（Accepted・issues なし）・staple・strict 署名検証・Gatekeeper 確認済み、配布用 ZIP（全ファイル SHA・`0755`・MIT）および読み取り専用 DMG（内容一致・マウント解除）も確認済み。別 Mac・実ログアウト／再起動・スリープは未検証 | 未提出・未公開。公開 API 要件と App Sandbox 互換性を調査中（別候補での検証・Apple 照会が必要） |
| **権限フロー** | 利用者本人によるアクセシビリティ／入力監視の 2 権限許可が必要 | 同じ権限フローが使えるかは調査中・未検証 |
| **最終配布物** | 署名・公証済みの DMG / ZIP および MIT License ソースコード（公証入力 ZIP は最終配布物ではない） | 未提出・未配布 |

## GitHub 配布（MIT / 先行版外部配布）について

- **ソース構成**: `0.3.3 (11)` のソース一式は製品ファイル 73 件とドキュメント 7 件・`LICENSE`・`.gitignore` で構成されています。独立開発の非公式アプリであり、メーカー製アプリ本体・他社ソースコード・他社資料は同梱せず、外部パッケージ依存もありません。実ユーザー設定・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡も含めません。
- **最終配布物の要件と確認済み状況**:
  - 一般向けの最終配布物（DMG / ZIP）には、Developer ID 署名・Hardened Runtime・セキュアタイムスタンプに加え、Apple 公証の承認、チケット添付（staple）、strict 署名検証、Gatekeeper の公証通過確認が必要です（ZIP 形式は公証入力 ZIP を流用せず、staple 済み `.app` から再作成します。手順は [BUILD.md](./BUILD.md)）。
  - `0.3.3 (11)` では `.app` 本体および配布用 DMG の双方で Apple 公証承認（Accepted・issues なし）・staple・strict 署名検証・Gatekeeper 通過確認まで完了しており、配布用 ZIP（全ファイル SHA・実行権限 `0755`・MIT 同梱）および読み取り専用 DMG（内容一致・マウント解除）も確認済みです。署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先は [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) です。
- **先行版の検証範囲**: Apple シリコン Mac（macOS 14 以降）＋ UGREEN M785DR（Bluetooth）の実機 1 台で受入確認済みですが、別 Mac・実ログアウト／再起動・スリープをまたぐ検証は未完です。

## Mac App Store 配布（Free 目標）に向けた調査・技術ギャップ

Mac App Store での無料公開を目標としていますが、現在は未提出・未公開です。現行ビルドは App Sandbox 無しの Developer ID 配布専用であり、そのまま提出することはできません。

- **App Sandbox 必須要件**: App Store Review Guidelines 2.4.5(i) に基づき App Sandbox が必須です。
- **公開 API 要件・App Sandbox 互換性の調査対象（別候補検証・Apple 照会が必要）**:
  - アクセシビリティ信頼確認ゲート（AX trust gate）と 2 権限（アクセシビリティ／入力監視）の許可フロー
  - `CGEvent` の session `defaultTap` およびイベント送信（post）
  - 対象デバイス識別の `SenderIDReader` による未文書化フィールド `CGEventField(rawValue: 87)` の使用（公開 API 要件適合および将来互換性を調査中。プライベートシンボルやプライベート API と断定せず、すべての `CGEvent` 利用が不可能とも断定しません）
  - 公開 IOKit 経由のネイティブ HID ポインター設定
  - App Sandbox コンテナ内での設定保存および自動起動・アプリ起動の仕組み
- **現時点の方針**: 現行と同機能での対応可否や審査合格を断定せず、また調査段階のまま機能を勝手に削減する方針も確定しません。

## Apple 公式参考資料

- [App Store Review Guidelines — Hardware Compatibility (2.4.5)](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility)
- [Protecting User Data with App Sandbox](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)
- [App Store Connect Help — Set a price](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price/)

## English Summary

- Distribution policy and verification status for `0.3.3 (11)` preview (`v0.3.3-preview.1`), targeting both free MIT distribution on GitHub (existing public repo `galaiworks/m785-control`, where the earlier `0.3.2` preview is already public; the release page provides the signed/notarized DMG/ZIP packages and MIT source) and free Mac App Store distribution (unsubmitted/unpublished; no paid tiers, ads, or subscriptions).
- **GitHub / external distribution**: Contains 73 product files, 7 docs, `LICENSE`, and `.gitignore` (no vendor code/docs, external dependencies, user data, logs, journals, keys, or internal evidence). Automated checks (160 tests / 0 failures + 3 independent tests, strict Swift + C release build, 8 languages / 344 keys / 334 coverage, C strict syntax), single-Mac acceptance (scroll reversal and pointer `0.10`), Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper pass for both `.app` and distribution DMG, plus ZIP integrity/permissions (`0755`)/MIT checks (re-archived from the stapled `.app`, never shipping an input ZIP) and read-only DMG content/unmount checks are complete. Separate-Mac, real logout/reboot, and sleep/wake tests remain unverified.
- **Mac App Store (unsubmitted / under investigation)**: Current builds are unsandboxed Developer ID builds and cannot be submitted. Guideline 2.4.5(i) requires App Sandbox, and compatibility with public API / Sandbox requirements (AX trust gate, 2-permission flow, `CGEvent` tap/post, `SenderIDReader`'s undocumented `CGEventField(rawValue: 87)`, public IOKit pointer setting, and sandboxed persistence/launch) is under investigation without claiming Store approval or prematurely dropping features.
