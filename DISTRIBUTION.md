# M785 Control 配布方針と公開状況

> `0.3.2 (10)` は公開準備中です。GitHub（MIT License・無料）と Mac App Store（無料）の双方でのアプリ無料公開を目標としています。課金・広告・サブスクリプションはありません。現時点で公開完了・審査提出・完成バイナリ配布はいずれも未完了です。

## 配布チャネルの違いと現在地

| 項目 | GitHub（ソース公開・外部配布） | Mac App Store（無料アプリ目標） |
|---|---|---|
| **価格・ライセンス** | 無料 / [MIT License（LICENSE）](./LICENSE) | 無料（Free）を目標（課金・広告・サブスクなし） |
| **対象リポジトリ／体制** | `galaiworks/m785-control`（public 公開準備中） | Apple Developer Program 加入済み（審査前・未提出） |
| **現行ビルドの適合性** | ローカルビルドおよび Developer ID 配布向け | **不適合**（App Sandbox 無し・Developer ID 専用のため提出不可） |
| **現在の検証状況** | 新ソース一式（`0.3.2 (10)`）自身で Root・独立 Checker 双方による 153 テスト（失敗 0 件）・strict Release ビルド・8 言語各 344 キー・C 構文チェック（`-Wall`/`-Wextra`/`-Werror`）を完了（既存候補で Developer ID 署名/HR/タイムスタンプも検証済み）。Apple 公証・staple・Gatekeeper 公証確認、別 Mac 検証、実機での物理受入、GitHub 公開は未完 | 未検証・審査前。別候補での技術検証と Apple への照会が必要 |
| **権限フロー** | 利用者本人によるアクセシビリティ／入力監視の 2 権限許可が必要 | 同じ権限フローが使えるかは未検証 |
| **完成バイナリ配布** | 未配布（公証入力 ZIP は最終配布物ではない） | 未提出・未配布 |

## GitHub 配布（MIT / 外部配布）について

- ソースコード（`0.3.2 (10)`：製品ファイル 72 件 + ドキュメント 7 件・`LICENSE`・`.gitignore`）は MIT License での公開準備中です。
- 独立開発の非公式アプリであり、メーカー製アプリ本体・他社ソースコード・他社資料は同梱せず、外部パッケージ依存もありません。
- 実ユーザー設定・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡はソース一式および配布物に含めません。
- 新ソース一式（`0.3.2 (10)`）自身での自動テスト・strict Release ビルド・多言語検証・C 構文チェックは完了済みですが、完成バイナリの外部配布を行うには、Developer ID 署名に加えて Apple 公証の承認、チケット添付（staple）、Gatekeeper の公証通過確認、別 Mac での初回導入検証、および実機での物理受入が必要です（公証入力 ZIP は最終配布物ではありません。手順は [BUILD.md](./BUILD.md)）。

## Mac App Store 配布（Free 目標）に向けた審査・技術ギャップ

Mac App Store での無料公開を目標としていますが、現在のビルドは App Sandbox 無しの Developer ID 配布専用であり、そのまま提出することはできません。

- **App Sandbox 必須要件**: App Store Review Guidelines 2.4.5(i) に基づき App Sandbox が必須です。
- **別候補での検証および Apple 照会が必要な要素**:
  - アクセシビリティ信頼確認ゲート（AX trust gate）と 2 権限（アクセシビリティ／入力監視）の許可フロー
  - `CGEvent` の session `defaultTap` およびイベント送信（post）
  - 対象デバイス識別の `SenderIDReader` による未文書化の送信元フィールド `CGEventField(rawValue: 87)` の使用（App Store の公開 API 要件への適合が未確認であり、将来の互換性上の懸念もある。ただし、プライベートシンボルやプライベート API と断定するものではなく、すべての `CGEvent` 利用が不可能であると断定するものでもありません）
  - 公開 IOKit 経由のネイティブ HID ポインター設定
  - App Sandbox コンテナ内での設定保存および自動起動・アプリ起動の仕組み
- **未確定事項の扱い**: 現時点で「現行と同機能で Mac App Store に対応できる」「審査に合格する」「登録済みである」とは断定しません。また、機能削減版へ切り替えるといった方針を独自に確定することもしません。

## Apple 公式参考資料

- [App Store Review Guidelines — Hardware Compatibility (2.4.5)](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility)
- [Protecting User Data with App Sandbox](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox)
- [App Store Connect Help — Set a price](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price/)

## English Summary

- `0.3.2 (10)` is in preparation for release. The goal is free distribution on both GitHub (MIT License, `galaiworks/m785-control`) and the Mac App Store (Free tier, Apple Developer Program enrolled), with no paid tiers, ads, or subscriptions. Neither public release nor Store submission is complete, and prebuilt binaries are not yet distributed.
- **GitHub / external distribution**: Export contains 72 product files plus 7 docs, `LICENSE`, and `.gitignore`, with no vendor apps/sources, external package dependencies, user configs, logs, recovery journals, keys, or internal evidence. Current builds are unsandboxed and Developer ID-oriented, requiring user-granted Accessibility and Input Monitoring. Both self-verification (Root) and independent verification (Checker) completed checks on the new `0.3.2 (10)` export itself (153 tests / 0 failures, strict Swift + C release build, 8 languages / 344 keys, and C `-Wall`/`-Wextra`/`-Werror` syntax checks; the prior candidate also passed Developer ID/HR/timestamp verification). Apple notarization/stapling/Gatekeeper pass verification, separate-Mac checks, physical acceptance, and GitHub publication remain pending (notarization input ZIPs are not final distribution artifacts).
- **Mac App Store (Free goal / pre-review)**: Current builds are not for Store submission. Guideline 2.4.5(i) requires App Sandbox, and separate-candidate verification plus Apple consultation are needed for the AX trust gate, 2-permission flow, `CGEvent` session `defaultTap`/posting, `SenderIDReader`'s use of the undocumented sender field `CGEventField(rawValue: 87)` (compliance with Store public API requirements is unverified and future compatibility is uncertain, without claiming it is a private symbol or that all `CGEvent` uses are private or impossible), public IOKit native HID pointer setting, and sandboxed container saving/app-launch. Store feasibility, approval, or registration is not claimed, and a reduced-feature build is not assumed.
- Official Apple references: App Store Review Guidelines (`#hardware-compatibility`), Protecting User Data with App Sandbox, and App Store Connect Help (`set-a-price`).
