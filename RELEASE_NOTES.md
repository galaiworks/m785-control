# M785 Control リリースノート

> `0.3.2 (10)` のソースコードと説明書は [MIT License（LICENSE）](./LICENSE) で公開準備中です（`galaiworks/m785-control`）。GitHub（MIT・無料）と Mac App Store（無料）の双方でのアプリ無料公開を目標としており、課金・広告・サブスクリプションはありません。完成バイナリは未配布です。

独立開発の非公式アプリです。メーカー製アプリ本体・他社ソースコード・他社資料は同梱せず、外部パッケージ依存もありません。

## 0.3.2 (10) の主な内容

- **ポインター感度設定の公開 IOKit 方式への刷新**:
  - ポインター調整の範囲を `0.10`〜`2.00`（`0.05` 刻み）とし、厳密な移動距離倍率ではなく対象デバイス向けの感度係数として扱う仕様へ改めました。
  - プロダクションコードでは `CGWarp` や座標の直接書き換えを使用せず、公開 IOKit ブリッジ経由で対象デバイスの `HIDMouseAcceleration` のみを設定します（他デバイスの設定は保持します）。
  - `1.00` 選択時に元値の復元を試行するほか、正常終了・停止・スリープ時にも対象デバイス・元値・自アプリの適用値が一致することを確認したうえで復元を試行します。失敗や競合が起きた場合はエラー表示および有界の復旧ジャーナル（`pointer-recovery.json`：同一起動内、最大 4 サービス／4096 バイト、1 ファイル、Mac 内のみ）へ記録します。強制終了や競合時まで含めた無条件の復元は保証しません。
  - 元設定が非対応条件（0 以下、リニア、未知のモード）の場合は非対応エラーとし、ボタン割り当ての常駐全体は止めずに継続します。
  - 従来バージョンで保存されていたポインター値が `2.00` 超〜`4.00` 以下の場合のみ、起動時に `2.00` へ自動クランプします。スクロール倍率（`0.25`〜`4.00`）は変更ありません。
- **既存の基本動作と多言語対応の維持**:
  - 新規導入時の初期ボタン割当（ホイール押し込み = Mission Control、親指の手前 = 戻る、親指の奥 = 閉じる `Cmd+W`、左右クリック = 通常動作）と既存設定の保持を維持しています。
  - 初回変換オフ、利用者本人による 2 権限（アクセシビリティ／入力監視）の許可（現在の外部配布版）、本人による任意設定の自動起動・前回状態復元、メニューバー常駐と明示的な終了を維持しています。
  - 8 言語・各 344 キーおよびアプリ別設定に対応しています。
- **ソース構成と配布方針ドキュメントの整備**:
  - `0.3.2 (10)` の新ソース一式は製品ファイル 72 件とドキュメント 7 件（新規 [DISTRIBUTION.md](./DISTRIBUTION.md) を含む）・`LICENSE`・`.gitignore` で構成されています。実ユーザー設定・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡は非同梱です。
  - GitHub 無料公開（MIT）と Mac App Store 無料公開目標・審査前ギャップの違いを [DISTRIBUTION.md](./DISTRIBUTION.md) に整理しました。

## 検証状況と未完了項目

- **新ソース一式（`0.3.2 (10)`）および既存候補での確認済み事項**:
  - 新ソース一式（`0.3.2 (10)`）自身について、自己検証（Root）および独立検証（Checker）の双方により、自動テスト 153 件・失敗 0 件、strict な Swift + C の `release` ビルド、8 言語・各 344 キーの整合性検証、および C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了済みです。
  - 既存候補では、Developer ID 署名・Hardened Runtime・セキュアタイムスタンプの検証に加え、検証用 Mac において `0.10` での OS 側ポインター加速低下、`1.00` での元値復元と復旧記録の解消、他デバイス設定の保持を確認しています。
- **未完了・未検証事項**:
  - 上記の完了は、Apple 公証・別 Mac 検証・実機での物理受入・Mac App Store 審査・GitHub 公開の完了を意味するものではありません。
  - Apple 公証（未送信・未承認・staple なし）、Gatekeeper の公証通過確認、別 Mac での初回導入検証は未完です。公証提出用の入力 ZIP は最終配布物ではありません。
  - ポインターを下げる側（`0.10` 等）の利用者本人の操作感（速度感・クリック位置）を含む実機での物理受入は確認待ちであり、上げる側（`2.00`）の飽和挙動やカーソル拡大との関係、Mac App Store 向けの審査・技術ギャップについては [KNOWN_ISSUES.md](./KNOWN_ISSUES.md) および [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください。

## 対応環境

- **対象**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）
- **未検証・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス（これらへの対応は約束しません）

## English Summary

- Source code and docs for `0.3.2 (10)` are being prepared for public release under the MIT License (`galaiworks/m785-control`). The goal is free distribution on both GitHub and the Mac App Store (no paid tiers, ads, or subscriptions). Prebuilt binaries are not yet distributed.
- Replaces pointer adjustment with a public IOKit bridge setting `HIDMouseAcceleration` on the target device only (no `CGWarp`/coordinate warping in production), using a `0.10`–`2.00` (step `0.05`) sensitivity factor rather than a strict distance multiplier. Attempts verified restoration on `1.00`, normal quit, stop, and sleep, recording failures/conflicts to a bounded local `pointer-recovery.json` (same boot, max 4 services / 4096 bytes, 1 file; no unconditional guarantee on force-quit/conflicts). Unsupported original modes report an error without stopping button remapping. Legacy pointer values in `(2.00, 4.00]` clamp to `2.00` on launch; scroll remains `0.25`–`4.00`.
- Preserves new-install button defaults, existing settings, conversion-off default, user-granted permissions (external build), opt-in launch-at-login/restore, menu bar residency, per-app profiles, and 8 languages (344 keys each). Export includes 72 product files plus 7 docs (adding `DISTRIBUTION.md`), `LICENSE`, and `.gitignore`, excluding user data, logs, journals, keys, and internal evidence.
- Both self-verification (Root) and independent verification (Checker) completed re-testing on the new `0.3.2 (10)` export itself: 153 tests (0 failures), strict Swift + C release build, 8-language/344-key checks, and C `-Wall`/`-Wextra`/`-Werror` syntax checks (the prior candidate also passed Developer ID/HR/timestamp verification and single-Mac lower/restore/other-device preservation checks). This does not complete Apple notarization/stapling/Gatekeeper checks (a notarization input ZIP is not a final distribution artifact), separate-Mac verification, physical acceptance/user feel confirmation for lower sensitivity, Mac App Store gap verification, or GitHub publication (see `KNOWN_ISSUES.md` and `DISTRIBUTION.md`).
