# M785 Control ビルド・検証・署名ガイド

> `0.3.3 (11)` 先行版（`v0.3.3-preview.1`）向けのビルド・検証・署名ガイドです。現在のビルド構成はローカル確認および Developer ID 配布専用であり、Mac App Store 提出用ではありません（配布方針の詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください）。

## 動作・ビルド環境

- **必須環境**: Xcode（C の公開 SDK を利用するため必須）、Swift 6 以降、Apple シリコン（M シリーズ）Mac、macOS 14 以降
- **依存関係**: 外部パッケージ依存なし（`Package.swift` のみで完結、メーカー製アプリ本体・他社ソースコード・他社資料は非同梱）
- **未検証・非保証**: 別 Mac 環境、Intel Mac、Windows、USB 受信機接続、他機種マウスへの対応は約束しません

## テストとローカルビルド

リポジトリルートで次を実行します。

```zsh
swift test -Xswiftc -warnings-as-errors
zsh scripts/build-app.sh staging/M785Control.app
```

### `scripts/build-app.sh` の処理と安全制限

- **実行する処理**: 8 言語・各 344 キーのローカライズ検証、Swift の警告をエラー化した Swift + C の Release ビルド（`-Xswiftc -warnings-as-errors` のみ適用し、C コードへ `-Werror` は付与しません）、Hardened Runtime（HR）の付与を行い、`0.3.3 (11)` のアプリバンドルを生成します。`M785_SIGN_IDENTITY` 未指定時のみローカルの ad-hoc 署名を適用します。
- **出力先の制限**: すでに存在する出力先、`dist` 配下、作業ツリー外の外部パスへの出力は拒否します。
- **成果物の位置づけ**: `M785_SIGN_IDENTITY` 未指定で生成される `staging/M785Control.app` はローカル確認用の未公証ビルドであり、一般配布用の完成バイナリではありません。
- **スクリプトが行わないこと**: C コードの `-Werror` 構文チェック、`/Applications` への自動インストール、権限付与（アクセシビリティ／入力監視）、ログイン項目登録、Apple 公証への提出、GitHub 公開は実行しません。

### C コードの構文チェック（ビルドスクリプトとは別の検証コマンド）

`scripts/build-app.sh` は C コードに `-Werror` を付けないため、C コードの厳格な構文チェックはスクリプトの自動処理ではなく、別の検証コマンドとしてリポジトリルートで実行します。

```zsh
xcrun clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I Sources/M785NativeHID/include Sources/M785NativeHID/M785NativeHID.c
```

## Developer ID 署名と現在の検証状況

Apple Developer Program への加入に加え、署名用マシンのキーチェーンに有効な `Developer ID Application` 証明書と秘密鍵を用意したうえで、次のように明示指定してビルドします（`YOUR_NAME (TEAMID)` は自身の identity に置き換えてください）。

```zsh
M785_SIGN_IDENTITY='Developer ID Application: YOUR_NAME (TEAMID)' zsh scripts/build-app.sh staging/signed/M785Control.app
```

- **指定ルールと付与設定**: `M785_SIGN_IDENTITY` は未指定時のみローカルの ad-hoc 署名となり、明示指定時は名前を含む `Developer ID Application` identity のみを受け付けます（空文字や `-` などの不正値は拒否します）。明示署名時は Hardened Runtime（HR）とセキュアタイムスタンプを付与します。
- **`0.3.3 (11)` の検証状況**:
  - **自動検証**: 自動テスト全 160 件合格（失敗 0 件）および独立追加テスト 3 件合格、Swift の警告をエラー化した Swift + C の Release ビルド、8 言語・各 344 キー（カバレッジ 334 キー）の整合性検証、別途の検証コマンドによる C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了済みです。
  - **実機受入（1 台）**: Apple シリコン Mac（macOS 14 以降）＋ UGREEN M785DR（Bluetooth）の実機 1 台にて、利用者本人がスクロール反転の成功、およびポインター感度 `0.10` の低速化とクリック位置のずれ・引っ掛かりがないことを確認済みです。
  - **署名・公証・配布パッケージ検証**: `.app` 本体および配布用 DMG の双方について、Developer ID 署名・Hardened Runtime・セキュアタイムスタンプ、Apple 公証承認（Accepted・issues なし）、チケット添付（staple）、strict 署名検証、Gatekeeper 通過確認まで完了しています。配布用 ZIP は staple 済み `.app` から作成して全ファイル SHA・実行権限（`0755`）・MIT 同梱を確認済み、配布用 DMG も読み取り専用構成・内容一致・マウント解除まで確認済みです。
  - **未検証・継続調査事項**: 別 Mac での初回導入検証、実ログアウト・再起動・スリープをまたぐ実機検証、および Mac App Store 向け調査・審査（未提出・未公開）は未完です。
- **署名と公証の違い**: Developer ID 署名だけでは Apple 公証済みになりません。また、公証提出用に作成する入力 ZIP は最終配布物ではありません。
- **機密情報の管理**: 証明書・秘密鍵・パスワード・認証情報、実ユーザー設定・診断ログ・復旧ジャーナル・内部証跡をリポジトリや配布物へ含めないでください。

## 公証と最終配布物に必要な条件

[配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) で署名・公証済みの最終配布物（DMG / ZIP）および MIT License のソースコードを提供するには、次の条件を満たす必要があります（認証情報を扱う具体的手順は、各環境で Apple 公式手順に従って安全に管理してください）。

1. **`.app` の公証・staple・Gatekeeper 確認**: Developer ID 署名済み `.app` の Apple 公証承認（Accepted）を確認し、`stapler` で `.app` へチケットを添付したうえで strict 署名検証と Gatekeeper 通過を確認します（`0.3.3 (11)` で確認済み）。ZIP 形式で配布する場合は、公証提出用入力 ZIP をそのまま使わず、staple 済みの `.app` から配布用 ZIP を再作成します。
2. **DMG の公証・staple・Gatekeeper 確認**: 配布用 DMG を `notarytool` で Apple 公証サービスへ提出して承認を確認し、`stapler` で DMG へチケット添付したうえで strict 署名検証と Gatekeeper 通過を確認します（`0.3.3 (11)` で確認済み）。
3. **配布ページ掲載時の明示事項**: 上記の条件を満たした配布物をリポジトリ `galaiworks/m785-control` の [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) へ掲載します。なお、先行版では別 Mac および実ログアウト・再起動・スリープをまたぐ検証が未完であることを利用者に明示します。

Mac App Store 向けは App Sandbox を含む要件が異なるため、本ガイドの手順によるビルドをそのまま提出することはできません（詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください）。

## 新規デバッグ時の設定分離

- 既存の保存設定に影響を与えずに新規導入状態などを確認したい場合は、起動引数 `--config-dir /ABSOLUTE/TEST/FOLDER` で設定保存先を分離できます。
- デバッグ用インスタンスと実運用の本体アプリで、同時にボタン変換を有効化しないでください。

## English Summary

- Build, test, and signing guide for `0.3.3 (11)` (`v0.3.3-preview.1`). Current builds target local verification and Developer ID distribution only, not Mac App Store submission.
- Requirements: Xcode, Swift 6+, Apple Silicon, macOS 14+, with no external package dependencies or vendor sources. Run `swift test -Xswiftc -warnings-as-errors`, `zsh scripts/build-app.sh staging/M785Control.app`, and the separate C check `xcrun clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I Sources/M785NativeHID/include Sources/M785NativeHID/M785NativeHID.c`. Explicit signing uses `M785_SIGN_IDENTITY='Developer ID Application: YOUR_NAME (TEAMID)' zsh scripts/build-app.sh staging/signed/M785Control.app` (applies HR and secure timestamp; rejects invalid identities and existing/`dist`/external output paths).
- Verified on `0.3.3 (11)`: 160 automated tests (0 failures) + 3 independent tests, strict Swift + C Release build, 8 languages (344 keys / 334 coverage), C strict syntax check, single-Mac acceptance (scroll reversal and pointer `0.10`), Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper pass for both `.app` and distribution DMG, plus ZIP integrity/permissions (`0755`)/MIT checks (re-archived from the stapled `.app`, never shipping an input ZIP) and read-only DMG content/unmount checks.
- Remaining checks & hygiene: Separate-Mac, real logout/reboot, and sleep/wake checks remain unverified, and Mac App Store submission remains unsubmitted. Never include credentials, keys, user configs, logs, journals, or internal evidence; use `--config-dir /ABSOLUTE/TEST/FOLDER` for isolated debugging.
