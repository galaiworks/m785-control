# M785 Control

> `0.3.2 (10)` のソースコードと説明書は [MIT License（LICENSE）](./LICENSE) で公開準備中です（`galaiworks/m785-control`）。GitHub（MIT・無料）と Mac App Store（無料）の双方でのアプリ無料公開を目標としており、課金・広告・サブスクリプションはありません。完成バイナリは未配布です。

UGREEN M785DR マウスのボタン操作・スクロール・ポインター感度を macOS でカスタマイズする、独立開発の非公式アプリです。UGREEN・Logitech 等の公式製品ではなく、メーカー製アプリ本体・他社ソースコード・他社資料は同梱していません。外部パッケージ依存もなく、手元の環境でローカルビルドできます。

## 対応環境

- **対象**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）
- **未検証・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス（これらへの対応は約束しません）

## 主な特徴

- **初期ボタン割当（新規導入時）**: ホイール押し込み = Mission Control、親指の手前 = 戻る、親指の奥 = 閉じる（`Cmd+W`）、左右クリック = 通常動作（既存の保存設定は維持します）
- **安全な開始と常駐**: 初回起動時はボタン変換がオフです。現在の外部配布版では、利用者本人が macOS の 2 権限（アクセシビリティ／入力監視）を許可したうえで有効化します（Mac App Store 版で同じフローが使えるかは未検証です）。自動起動と前回状態の復元も本人による任意設定です。ウィンドウを閉じてもメニューバーに常駐し、終了は明示的な終了メニューから行います
- **ポインター感度とスクロール**: ポインター感度は `0.10`〜`2.00`（`0.05` 刻み）の感度係数として公開 IOKit 経由で対象デバイスのみに設定します（移動座標の強制書き換えは不使用、`1.00` や終了・停止・スリープ時に一致確認のうえ元値復元を試行）。スクロール倍率は `0.25`〜`4.00` です
- **多言語・アプリ別設定**: 8 言語（日本語・英語・簡体字中国語・韓国語・スペイン語・フランス語・ドイツ語・ポルトガル語、各 344 キー）およびアプリ別設定に対応しています

## ドキュメント

- **利用者向け**
  - [導入・初期設定ガイド（INSTALL.md）](./INSTALL.md)
  - [プライバシーとデータ取り扱い（PRIVACY.md）](./PRIVACY.md)
  - [リリースノート（RELEASE_NOTES.md）](./RELEASE_NOTES.md)
  - [既知の問題（KNOWN_ISSUES.md）](./KNOWN_ISSUES.md)
- **配布・開発者向け**
  - [配布方針と公開状況（DISTRIBUTION.md）](./DISTRIBUTION.md)
  - [ビルド・検証・署名ガイド（BUILD.md）](./BUILD.md)

## ソース構成

`0.3.2 (10)` のソース一式は、製品ファイル 72 件とドキュメント一式・`LICENSE`・`.gitignore` で構成されています。実ユーザーの設定ファイル・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡は同梱していません。

- `Package.swift`: Swift Package 定義（外部パッケージ依存なし）
- `Sources/`: アプリ本体のソースコード（Swift および公開 IOKit 用 C ブリッジ）
- `Tests/`: 自動テスト一式
- `scripts/`: ビルド・アイコン生成・多言語検証補助スクリプト

## ライセンス

- [MIT License（LICENSE）](./LICENSE) — Copyright (c) 2026 galaiworks
- 著作権表示と許諾表示を保持することを条件に、無償利用・改変・再配布・商用利用が可能です。

## English Summary

- Source code and docs for `0.3.2 (10)` are being prepared for public release under the MIT License (`galaiworks/m785-control`). The goal is free distribution on both GitHub and the Mac App Store with no paid tiers, ads, or subscriptions. Prebuilt binaries are not yet distributed.
- Unofficial, independently developed macOS utility for UGREEN M785DR over Bluetooth on Apple Silicon (macOS 14+); no vendor apps, third-party sources/docs, or external package dependencies. Intel Macs, Windows, USB receivers, and other mice are unverified.
- New-install defaults: wheel = Mission Control, rear thumb = Back, front thumb = Close (`Cmd+W`), normal left/right clicks, preserving existing settings. Conversion starts off; the current external distribution requires user-granted Accessibility and Input Monitoring (Mac App Store compatibility of this flow is unverified). Launch-at-login and state restoration are opt-in; closing the window keeps the app in the menu bar until explicit Quit.
- Pointer sensitivity (`0.10`–`2.00`, step `0.05`) adjusts only the target device via a public IOKit bridge without warping coordinates and attempts verified restoration on `1.00`, quit, stop, or sleep; scroll remains `0.25`–`4.00`. Supports 8 languages (344 keys each) and per-app profiles.
- Export excludes real user settings, diagnostic logs, recovery journals, certificates, private keys, and internal evidence. See `INSTALL.md`, `PRIVACY.md`, `RELEASE_NOTES.md`, `KNOWN_ISSUES.md`, `DISTRIBUTION.md`, and `BUILD.md`. Licensed under the MIT License (`LICENSE`, Copyright (c) 2026 galaiworks).
