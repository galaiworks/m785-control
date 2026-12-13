# M785 Control 導入・初期設定ガイド

> `0.3.3 (11)` 先行版（`v0.3.3-preview.1`）の導入・初期設定ガイドです。署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先は [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1)（`galaiworks/m785-control`）です。`.app` 本体および配布用 DMG の双方で Apple 公証承認・staple・strict 署名検証・Gatekeeper 確認まで完了しています。手元でソースからビルドする場合は [BUILD.md](./BUILD.md)、配布方針の詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください。

UGREEN M785DR 用の独立開発・非公式カスタマイズアプリの導入手順です（無料・MIT License・課金/広告/サブスクリプションなし、メーカー製アプリ本体や他社ソースは非同梱、外部パッケージ依存なし）。

## 対応環境

- **対象・確認済み環境**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）※実機 1 台で確認
- **先行版での未検証項目**: 別 Mac での初回導入・動作、実ログアウト・再起動・スリープをまたぐ実機動作
- **非対応・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス

## インストールと初期設定（外部配布版・ローカルビルド版）

1. [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) から署名・公証済みの DMG または ZIP をダウンロードして展開するか、[BUILD.md](./BUILD.md) の手順でローカルビルドした `M785Control.app` を用意します。
2. `M785Control.app` を「アプリケーション」フォルダへ入れて起動します。起動がブロックされた場合は、入手した配布物の署名・公証状況を確認してください。
3. macOS の Bluetooth 設定で UGREEN M785DR を接続します。
4. アプリ内の「権限・設定管理」から、利用者本人が **アクセシビリティ** と **入力監視** の 2 権限を許可します（案内が出たらアプリを開き直します）。これら 2 権限は現在の外部配布版で必要であり、Mac App Store での互換性は調査中です。
5. 初回起動時はボタン変換がオフです。権限許可後に、利用者本人がアプリ内で変換をオンにしてください。
6. ログイン時の自動起動と前回状態の復元は、必要な場合のみ利用者本人がオンにします（任意設定／opt-in）。

## 初期ボタン割当とポインター・スクロール設定

### 初期ボタン割当（新規導入時のみ）

既存の保存設定は維持されます（ただし、従来バージョンでポインター設定を `2.00` 超〜`4.00` 以下で保存していた場合のみ、起動時に `2.00` へ自動調整されます）。

- **ホイール押し込み**: Mission Control（macOS のショートカット設定に依存する場合があります）
- **親指の手前**: 戻る（対応アプリでのみ動作します）
- **親指の奥**: 閉じる `Cmd+W`（前面のウィンドウ／タブに送信され、未保存の確認は各アプリの動作に従います）
- **左右クリック**: 通常動作

### ポインター感度とスクロール

- **ポインター感度（`0.10`〜`2.00`、`0.05` 刻み）**: 移動距離の厳密な倍率ではなく、対象マウスに対する OS 側のポインター感度係数として設定します（公開 IOKit 経由で対象デバイスのみに適用し、座標の強制書き換えは使用しません）。実機では `0.10` での低速化とクリック位置のずれ・引っ掛かりがないことを確認済みです。一方、環境によっては `2.00` が上限に飽和する場合があります（詳細は [KNOWN_ISSUES.md](./KNOWN_ISSUES.md)）。
- **元値の復元**: `1.00` に戻すと元値の復元を試行します。正常終了・停止・スリープ時にも、対象デバイス・元値・自アプリの適用値が一致することを確認したうえで復元を試行します。ただし、強制終了や他アプリ・OS 設定変更との競合時まで含めた無条件の復元は保証しません（実ログアウト・再起動・スリープをまたぐ実機検証も未完です）。
- **非対応モード**: 元の設定が非対応状態（0 以下、リニア、未知のモード）の場合はポインター調整のみ非対応エラーとなり、ボタン割り当ての常駐全体は停止しません。
- **スクロール設定**: 倍率 `0.25`〜`4.00` および縦横反転に対応しています（`0.3.3 (11)` で非スムーズ縦横ホイールの二重適用を修正し、実機で反転成功を確認済みです）。

### 常駐と終了

- ウィンドウを閉じてもメニューバーに常駐します。終了するときは明示的な終了（Quit）メニューから終了してください。
- 8 言語（各 344 キー）およびアプリ別設定に対応しています。

## アンインストール手順

1. アプリ内で「ログイン時起動」をオフにします。
2. メニューバー等の明示的な終了（Quit）メニューからアプリを終了します。終了時にポインター設定の復元失敗が表示された場合は、macOS のシステム設定等でポインター速度を確認してください。
3. macOS のシステム設定で、アクセシビリティと入力監視の権限を解除します。
4. 「アプリケーション」フォルダの `M785Control.app` をゴミ箱へ移します。
5. 保存設定ファイルや復旧ジャーナル（`pointer-recovery.json`）も削除したい場合は、**アプリの終了と復元完了を確認したうえで**手動削除してください。アプリ動作中に復旧ジャーナルを削除しないでください。

## English Summary

- Installation guide for `0.3.3 (11)` preview (`v0.3.3-preview.1`). Both `.app` and distribution DMG have passed Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper checks. Obtain the signed, notarized DMG/ZIP packages or MIT source from the `galaiworks/m785-control` release page, or build locally via `BUILD.md`.
- Verified on one Apple Silicon Mac (macOS 14+) with UGREEN M785DR over Bluetooth; separate-Mac, real logout/reboot, and sleep/wake tests are pending, and Intel/Windows/USB/other mice are unverified.
- Copy `M785Control.app` to Applications, pair the mouse over Bluetooth, grant Accessibility and Input Monitoring in-app (required for external builds; Mac App Store compatibility is under investigation), and enable conversion manually (off by default; launch-at-login and state restoration are opt-in).
- Pointer sensitivity (`0.10`–`2.00`, step `0.05`) is a target-only OS sensitivity factor via public IOKit (no coordinate warping; `0.10` slowdown without offset/stutter confirmed on real hardware; `2.00` may saturate on some setups) with verified restore attempts on `1.00`, quit, stop, or sleep. Scroll (`0.25`–`4.00`) and reversal include the `0.3.3 (11)` non-smooth wheel fix.
- To uninstall: turn off launch-at-login, quit explicitly, revoke both permissions, trash `M785Control.app`, and only after confirming exit/restoration optionally delete settings and `pointer-recovery.json` (never while running).
