# M785 Control

> `0.3.3 (11)` 先行版（プレビュー版、`v0.3.3-preview.1`）の説明書・ソースコードです（[MIT License（LICENSE）](./LICENSE)、無料）。署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先は、リポジトリ `galaiworks/m785-control` の [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) です。GitHub（MIT・無料）での先行配布と Mac App Store（無料・未提出）の双方を目標としており、課金・広告・サブスクリプションはありません。`0.3.3 (11)` は `.app` 本体および配布用 DMG の双方で Apple 公証承認・チケット添付（staple）・strict 署名検証・Gatekeeper 通過確認まで完了しています。

UGREEN M785DR マウスのボタン操作・スクロール・ポインター感度を macOS でカスタマイズする、独立開発の非公式アプリです。UGREEN・Logitech 等の公式製品ではなく、メーカー製アプリ本体・他社ソースコード・他社資料は同梱していません。外部パッケージ依存もなく、手元の環境でローカルビルドできます。

## 対応環境

- **対象・確認済み環境**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）※実機 1 台で確認
- **先行版での未検証項目**: 別 Mac での初回導入・動作、実ログアウト・再起動・スリープをまたぐ実機動作
- **非対応・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス（これらへの対応は約束しません）

## 主な特徴

- **初期ボタン割当（新規導入時）**: ホイール押し込み = Mission Control、親指の手前 = 戻る、親指の奥 = 閉じる（`Cmd+W`）、左右クリック = 通常動作（既存の保存設定は維持します）
- **安全な開始と常駐**: 初回起動時はボタン変換がオフです。現在の外部配布版では、利用者本人が macOS の 2 権限（アクセシビリティ／入力監視）を許可したうえで有効化します（Mac App Store での互換性は調査中です）。自動起動と前回状態の復元も本人による任意設定です。ウィンドウを閉じてもメニューバーに常駐し、終了は明示的な終了メニューから行います
- **ポインター感度とスクロール**:
  - ポインター感度は `0.10`〜`2.00`（`0.05` 刻み）の OS 側感度係数として公開 IOKit 経由で対象デバイスのみに設定します（厳密な移動距離倍率ではなく、環境により `2.00` が上限に飽和する場合があります）。移動座標の強制書き換えは使わず、`1.00` や終了・停止・スリープ時に一致確認のうえ元値復元を試行します。実機では `0.10` での低速化とクリック位置のずれ・引っ掛かりがないことを確認済みです
  - スクロール倍率は `0.25`〜`4.00`、縦横のスクロール反転に対応しています。`0.3.3 (11)` で非スムーズ縦横ホイールの二重適用を修正し、実機で反転動作を確認済みです
- **多言語・アプリ別設定**: 8 言語（日本語・英語・簡体字中国語・韓国語・スペイン語・フランス語・ドイツ語・ポルトガル語、各 344 キー／カバレッジ 334 キー検証済み）およびアプリ別設定に対応しています

## 配布とドキュメント

- **配布**: [配布ページ（v0.3.3-preview.1）](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) — 署名・公証済みの DMG / ZIP および MIT License ソースコードの入手先（無料）
- **利用者向け**
  - [導入・初期設定ガイド（INSTALL.md）](./INSTALL.md)
  - [プライバシーとデータ取り扱い（PRIVACY.md）](./PRIVACY.md)
  - [リリースノート（RELEASE_NOTES.md）](./RELEASE_NOTES.md)
  - [既知の問題（KNOWN_ISSUES.md）](./KNOWN_ISSUES.md)
- **配布・開発者向け**
  - [配布方針と公開状況（DISTRIBUTION.md）](./DISTRIBUTION.md)
  - [ビルド・検証・署名ガイド（BUILD.md）](./BUILD.md)

## ソース構成

`0.3.3 (11)` のソース一式は、製品ファイル 73 件とドキュメント 7 件・`LICENSE`・`.gitignore` で構成されています。実ユーザーの設定ファイル・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡は同梱していません。

- `Package.swift`: Swift Package 定義（外部パッケージ依存なし）
- `Sources/`: アプリ本体のソースコード（Swift および公開 IOKit 用 C ブリッジ）
- `Tests/`: 自動テスト一式
- `scripts/`: ビルド・アイコン生成・多言語検証補助スクリプト

## ライセンス

- [MIT License（LICENSE）](./LICENSE) — Copyright (c) 2026 galaiworks
- 著作権表示と許諾表示を保持することを条件に、無償利用・改変・再配布・商用利用が可能です。

## English Summary

- `0.3.3 (11)` preview (`v0.3.3-preview.1`) is a free MIT-licensed release line in `galaiworks/m785-control` (the release page provides the signed/notarized DMG/ZIP packages and MIT source; free Mac App Store distribution is also targeted and unsubmitted). Both the `.app` bundle and distribution DMG have passed Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper checks.
- Unofficial, independently developed macOS utility for UGREEN M785DR (Bluetooth) on Apple Silicon (macOS 14+), verified on one real Mac with no vendor code/docs or external package dependencies. Separate-Mac, real logout/reboot, and sleep/wake tests are pending; Intel, Windows, USB receivers, and other mice are unverified.
- Preserves safe defaults (conversion starts off, user-granted Accessibility/Input Monitoring for external builds, opt-in launch-at-login/restore, menu bar residency). `0.3.3 (11)` fixes non-smooth vertical/horizontal wheel double application, confirmed on real hardware along with pointer sensitivity `0.10` slowdown without offset or stutter (`0.10`–`2.00` is an OS sensitivity factor via public IOKit, not a strict distance multiplier, and `2.00` may saturate on some setups).
- Source export contains 73 product files, 7 docs, `LICENSE`, and `.gitignore` (excluding user configs, logs, journals, keys, and internal evidence), supporting 8 languages (344 keys each / 334 coverage) and per-app profiles.
