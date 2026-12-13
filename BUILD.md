# M785 Control ビルド・検証・署名ガイド

> 公開準備中のソースコード（`0.3.2 (10)`）向けのビルド・署名ガイドです。完成バイナリは未配布です。現在のビルド構成はローカル確認および Developer ID 配布専用であり、Mac App Store 提出用ではありません（配布方針の詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください）。

## 動作・ビルド環境

- **必須環境**: Xcode（C の公開 SDK を利用するため必須）、Swift 6 以降、Apple シリコン（M シリーズ）Mac、macOS 14 以降
- **依存関係**: 外部パッケージ依存なし（`Package.swift` のみで完結、メーカー製アプリ本体・他社ソースコード・他社資料は非同梱）
- **未検証・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウスへの対応は約束しません

## テストとローカルビルド

リポジトリルートで次を実行します。

```zsh
swift test -Xswiftc -warnings-as-errors
zsh scripts/build-app.sh staging/M785Control.app
```

### `scripts/build-app.sh` の処理と安全制限

- **実行する処理**: 8 言語・各 344 キーのローカライズ検証、Swift の警告をエラー化した Swift + C の Release ビルド（`-Xswiftc -warnings-as-errors` のみ適用し、C コードへ `-Werror` は付与しません）、Hardened Runtime（HR）の付与を行い、`0.3.2 (10)` のアプリバンドルを生成します。`M785_SIGN_IDENTITY` 未指定時のみローカルの ad-hoc 署名を適用します。
- **出力先の制限**: すでに存在する出力先、`dist` 配下、作業ツリー外の外部パスへの出力は拒否します。
- **成果物の位置づけ**: `M785_SIGN_IDENTITY` 未指定で生成される `staging/M785Control.app` はローカル確認用の未公証ビルドであり、一般配布用の完成バイナリではありません。
- **スクリプトが行わないこと**: C コードの `-Werror` 構文チェック、`/Applications` への自動インストール、権限付与（アクセシビリティ／入力監視）、ログイン項目登録、Apple 公証への提出、GitHub 公開は実行しません。

### C コードの構文チェック（ビルドスクリプトとは別の検証コマンド）

`scripts/build-app.sh` は C コードに `-Werror` を付けないため、C コードの厳格な構文チェックはスクリプトの自動処理ではなく、別の検証コマンドとしてリポジトリルートで実行します。

```zsh
xcrun clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I Sources/M785NativeHID/include Sources/M785NativeHID/M785NativeHID.c
```

## Developer ID 署名と現在の検証状況

- Apple Developer Program への加入に加え、署名用マシンのキーチェーンに有効な `Developer ID Application` 証明書と秘密鍵を用意したうえで、次のように明示指定してビルドします（`YOUR_NAME (TEAMID)` は自身の identity に置き換えてください）。

```zsh
M785_SIGN_IDENTITY='Developer ID Application: YOUR_NAME (TEAMID)' zsh scripts/build-app.sh staging/signed/M785Control.app
```

- **指定ルールと付与設定**: `M785_SIGN_IDENTITY` は未指定時のみローカルの ad-hoc 署名となり、明示指定時は名前を含む `Developer ID Application` identity のみを受け付けます（空文字や `-` などの不正値は拒否します）。明示署名時は Hardened Runtime（HR）とセキュアタイムスタンプを付与します。
- **検証状況の区別**:
  - 新しいソース一式（`0.3.2 (10)`）自身については、自己検証（Root）および独立検証（Checker）の双方により、153 件の自動テスト全件合格（失敗 0 件）、Swift の警告をエラー化した Swift + C の Release ビルド、8 言語・各 344 キーの整合性検証、および別途の検証コマンドによる C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了済みです（既存のリリース候補では Developer ID 署名・Hardened Runtime・セキュアタイムスタンプの検証も確認済みです）。
  - ただし、これらは Apple 公証・別 Mac での動作検証・実機での物理受入・Mac App Store 審査・GitHub 公開の完了を意味するものではありません。
- **署名と公証の違い**: Developer ID 署名だけでは Apple 公証済みになりません。また、公証提出用に作成する入力 ZIP は最終配布物ではありません。
- **機密情報の管理**: 証明書・秘密鍵・パスワード・認証情報、実ユーザー設定・診断ログ・復旧ジャーナル・内部証跡をリポジトリや配布物へ含めないでください。

## 公証と一般配布前の確認手順

現時点で Apple 公証は未送信・未承認（チケット未添付 / staple なし）、Gatekeeper の公証通過も未確認であり、別 Mac での検証も未完です。完成バイナリの一般配布には次の確認が必要です（認証情報を扱う具体的手順は、各環境で Apple 公式手順に従って安全に管理してください）。

1. **公証提出と結果確認**: Developer ID 署名済み成果物を `notarytool` で Apple 公証サービスへ提出し、承認を確認します（提出用 ZIP をそのまま最終配布物として扱いません）。
2. **チケット添付**: `stapler` で公証チケットを対応する `.app` バンドル・DMG・pkg へ添付します（ZIP 形式は直接 staple できないため、公証承認後に `.app` へ staple したうえで配布用 ZIP を再作成します）。
3. **Gatekeeper 検証と別 Mac 確認**: Gatekeeper の公証通過検証を終えたうえで、別 Mac での初回導入動作を確認します。

Mac App Store 向けは App Sandbox を含む要件が異なるため、本ガイドの手順によるビルドをそのまま提出することはできません（詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください）。

## 新規デバッグ時の設定分離

- 既存の保存設定に影響を与えずに新規導入状態などを確認したい場合は、起動引数 `--config-dir /ABSOLUTE/TEST/FOLDER` で設定保存先を分離できます。
- デバッグ用インスタンスと実運用の本体アプリで、同時にボタン変換を有効化しないでください。

## English Summary

- Build and signing guide for the `0.3.2 (10)` source export (in preparation for release). Prebuilt binaries are not yet distributed. The current build targets local verification and Developer ID distribution only, not Mac App Store submission (see `DISTRIBUTION.md`).
- Requirements: Xcode (required for public C SDK headers), Swift 6+, Apple Silicon, macOS 14+, with no external package dependencies or vendor apps/sources; Intel, Windows, USB receivers, and other mice are unverified.
- Run `swift test -Xswiftc -warnings-as-errors` and `zsh scripts/build-app.sh staging/M785Control.app` from the repo root. The script validates 8 languages (344 keys each), builds Swift + C Release binaries for `0.3.2 (10)` with Swift warnings treated as errors (`-Xswiftc -warnings-as-errors` only; it does not pass `-Werror` to C), applies Hardened Runtime, uses local ad-hoc signing only when `M785_SIGN_IDENTITY` is unset, rejects existing/`dist`/external paths, and never runs C `-Werror` syntax checks, auto-installs, grants permissions, notarizes, or publishes. Run C strict syntax checks separately with `xcrun clang -std=c11 -Wall -Wextra -Werror -fsyntax-only -I Sources/M785NativeHID/include Sources/M785NativeHID/M785NativeHID.c`.
- Explicit signing requires a named `Developer ID Application` identity in `M785_SIGN_IDENTITY` (rejects empty/`-`; applies HR and secure timestamp). Both self-verification (Root) and independent verification (Checker) have completed re-testing on the new `0.3.2 (10)` export itself: 153 tests (0 failures), Swift + C Release build with Swift warnings treated as errors, 8-language/344-key checks, and the separate C `-Wall`/`-Wextra`/`-Werror` syntax check (the prior candidate also passed Developer ID/HR/timestamp verification). This does not mean notarization, separate-Mac testing, physical acceptance, Mac App Store readiness, or GitHub publication is complete.
- Notarization has not been submitted or approved, no ticket is stapled (stapling applies to supported `.app`/DMG/pkg artifacts; for ZIP distribution, staple the `.app` first and re-create the ZIP), Gatekeeper notarized verification and separate-Mac testing are pending, and a notarization input ZIP is not a final distribution artifact. Never include credentials, keys, user configs, logs, journals, or internal evidence. Use `--config-dir /ABSOLUTE/TEST/FOLDER` for isolated debugging without enabling conversion on two instances at once.
