# M785 Control 導入・初期設定ガイド

> `0.3.2 (10)` のソースコードと説明書は公開準備中です。新ソース一式自身での自動テスト・strict Release ビルド・多言語検証・C 構文チェックは実施済みですが、完成バイナリは未配布であり、Apple 公証・Gatekeeper 公証確認・別 Mac での初回導入検証および実機での物理受入は完了していません。現時点で試す場合は [BUILD.md](./BUILD.md) の手順でローカルビルドしてください。配布状況の詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください。

UGREEN M785DR 用の独立開発・非公式カスタマイズアプリの導入手順です（無料公開目標・課金/広告/サブスクリプションなし、メーカー製アプリ本体や他社ソースは非同梱、外部パッケージ依存なし）。

## 対応環境

- **対象**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）
- **未検証・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス

## インストールと初期設定（現在の外部配布・ローカルビルド版）

1. 用意した `M785Control.app`（現時点ではローカルビルド品）を「アプリケーション」フォルダへ入れて起動します。起動がブロックされた場合は、署名・公証の状況を確認してください。
2. macOS の Bluetooth 設定で UGREEN M785DR を接続します。
3. アプリ内の「権限・設定管理」から、利用者本人が **アクセシビリティ** と **入力監視** の 2 権限を許可します（案内が出たらアプリを開き直します）。これら 2 権限は現在の外部配布版で必要であり、Mac App Store 版で同じ権限フローが使えるかは未検証です。
4. 初回起動時はボタン変換がオフです。権限許可後に、利用者本人がアプリ内で変換をオンにしてください。
5. ログイン時の自動起動と前回状態の復元は、必要な場合のみ利用者本人がオンにします（任意設定／opt-in）。

## 初期ボタン割当とポインター・スクロール設定

### 初期ボタン割当（新規導入時のみ）

既存の保存設定は維持されます（ただし、従来バージョンでポインター設定を `2.00` 超〜`4.00` 以下で保存していた場合のみ、起動時に `2.00` へ自動調整されます）。

- **ホイール押し込み**: Mission Control（macOS のショートカット設定に依存する場合があります）
- **親指の手前**: 戻る（対応アプリでのみ動作します）
- **親指の奥**: 閉じる `Cmd+W`（前面のウィンドウ／タブに送信され、未保存の確認は各アプリの動作に従います）
- **左右クリック**: 通常動作

### ポインター感度とスクロール

- **ポインター感度（`0.10`〜`2.00`、`0.05` 刻み）**: 移動距離の厳密な倍率ではなく、対象マウスに対する OS 側のポインター感度係数として設定します（公開 IOKit 経由で対象デバイスのみに適用し、座標の強制書き換えは使用しません）。
- **元値の復元**: `1.00` に戻すと元値の復元を試行します。正常終了・停止・スリープ時にも、対象デバイス・元値・自アプリの適用値が一致することを確認したうえで復元を試行します。ただし、強制終了や他アプリ・OS 設定変更との競合時まで含めた無条件の復元は保証しません。
- **非対応モード・注意点**: 元の設定が非対応状態（0 以下、リニア、未知のモード）の場合はポインター調整のみ非対応エラーとなり、ボタン割り当ての常駐全体は停止しません。上げる側の上限挙動や未検証の操作感については [KNOWN_ISSUES.md](./KNOWN_ISSUES.md) を確認してください。
- **スクロール倍率**: `0.25`〜`4.00`（従来通り）。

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

- Source code and docs for `0.3.2 (10)` are in preparation for release; automated tests, strict release build, localization, and C syntax checks on the new export itself have been completed, while prebuilt binaries are not yet distributed pending Apple notarization, Gatekeeper verification, separate-Mac checks, and physical acceptance (build locally via `BUILD.md` for now; see `DISTRIBUTION.md`).
- Targets Apple Silicon, macOS 14+, and UGREEN M785DR via Bluetooth (Intel, Windows, USB receivers, and other mice are unverified). Place `M785Control.app` in Applications and pair the mouse over Bluetooth.
- The current external build requires user-granted Accessibility and Input Monitoring permissions (Mac App Store compatibility of this flow is unverified). Conversion starts off, and launch-at-login and state restoration are opt-in.
- New-install defaults (wheel = Mission Control, rear thumb = Back, front thumb = Close `Cmd+W`, normal left/right clicks) preserve existing settings, except legacy pointer values in `(2.00, 4.00]` are clamped to `2.00` on launch. Pointer sensitivity (`0.10`–`2.00`, step `0.05`) is a target-only sensitivity factor via public IOKit (no coordinate warping) with verified restoration on `1.00`, quit, stop, or sleep (unconditional recovery after force-quit/conflicts is not guaranteed; see `KNOWN_ISSUES.md`). Scroll remains `0.25`–`4.00`.
- Closing the window keeps the app in the menu bar until explicit Quit. To uninstall: turn off launch-at-login, quit explicitly (check pointer settings if a restore failure is shown), revoke both permissions, move the app to Trash, and only after verifying exit/restoration optionally remove settings and `pointer-recovery.json` (never delete the journal while running).
