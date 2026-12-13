# M785 Control リリースノート

> `0.3.3 (11)` 先行版（プレビュー版、`v0.3.3-preview.1`）のリリースノートです。[MIT License（LICENSE）](./LICENSE) の無料配布版（課金・広告・サブスクリプションなし）であり、署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先はリポジトリ `galaiworks/m785-control` の [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) です。`.app` 本体および配布用 DMG の双方で Apple 公証承認・staple・strict 署名検証・Gatekeeper 通過確認まで完了しています。

独立開発の非公式アプリです。メーカー製アプリ本体・他社ソースコード・他社資料は同梱せず、外部パッケージ依存もありません。

## 0.3.3 (11) の主な変更点と機能

- **非スムーズ縦横ホイールの二重適用を修正**:
  - 通常のノッチ付き（非スムーズ）縦・横ホイール入力において、`line` / `point` / `fixed` 軸へ倍率・反転処理が二重適用されていた不具合を修正しました。
  - 実機（UGREEN M785DR）にてスクロール反転が意図どおりに動作することを確認済みです。
- **ポインター感度設定（公開 IOKit 方式）と実機受入**:
  - ポインター感度は `0.10`〜`2.00`（`0.05` 刻み）の OS 側感度係数として公開 IOKit 経由で対象デバイスのみに設定します（厳密な移動距離倍率ではなく、環境により `2.00` が上限に飽和する場合があります。座標の強制書き換えは不使用）。
  - 実機にて `0.10` での低速化、およびクリック位置のずれ・引っ掛かりがないことを利用者本人が確認しました。
  - `1.00` 選択時や正常終了・停止・スリープ時に一致確認のうえ元値復元を試行し、失敗・競合時はエラー表示と有界の復旧ジャーナル（`pointer-recovery.json`：同一起動内、最大 4 サービス／4096 バイト、1 ファイル、Mac 内のみ）へ記録します（強制終了や競合時まで含めた無条件の復元は非保証）。非対応モード時はボタン割り当ての常駐を止めずに継続します。従来バージョンの `2.00` 超〜`4.00` 以下の保存値のみ起動時に `2.00` へ調整します。スクロール倍率は `0.25`〜`4.00` です。
- **基本動作・多言語対応・ソース構成**:
  - 新規導入時の初期ボタン割当（ホイール押し込み = Mission Control、親指の手前 = 戻る、親指の奥 = 閉じる `Cmd+W`、左右クリック = 通常動作、既存設定維持）、初回変換オフ、利用者本人による 2 権限（アクセシビリティ／入力監視）許可（外部配布版）、任意設定の自動起動・前回状態復元、メニューバー常駐と明示的終了、アプリ別設定に対応しています。
  - 8 言語・各 344 キー（カバレッジ 334 キー検証済み）に対応しています。
  - `0.3.3 (11)` のソース一式は製品ファイル 73 件とドキュメント 7 件・`LICENSE`・`.gitignore` で構成され、実ユーザー設定・診断ログ・復旧ジャーナル・証明書・秘密鍵・内部証跡は非同梱です。

## 検証状況と未検証・継続調査事項

- **確認済み事項**:
  - **自動検証**: 自動テスト全 160 件合格（失敗 0 件）および独立追加テスト 3 件合格、strict な Swift + C の Release ビルド、8 言語・各 344 キー（カバレッジ 334 キー）の整合性検証、C コードの `-Wall` / `-Wextra` / `-Werror` 構文チェックを完了済みです。
  - **実機受入（1 台）**: Apple シリコン Mac（macOS 14 以降）＋ UGREEN M785DR（Bluetooth 接続）の実機 1 台にて、利用者本人がスクロール反転の成功、およびポインター感度 `0.10` の低速化とクリック位置のずれ・引っ掛かりがないことを確認済みです。また `1.00` での元値復元と復旧記録の解消、他デバイス設定の保持も確認しています。
  - **署名・公証・配布パッケージ検証**: `.app` 本体および配布用 DMG の双方について Developer ID 署名・Hardened Runtime・セキュアタイムスタンプ、Apple 公証承認（Accepted・issues なし）、チケット添付（staple）、strict 署名検証、Gatekeeper 通過確認まで完了済みです。配布用 ZIP は staple 済み `.app` から作成して全ファイル SHA・実行権限（`0755`）・MIT 同梱を確認済み、配布用 DMG も読み取り専用構成・内容一致・マウント解除まで確認済みです（公証入力 ZIP は最終配布物ではありません）。
- **未検証・継続調査事項**:
  - 別 Mac での初回導入・動作検証、実ログアウト・再起動・スリープをまたぐ実機検証は未検証です。
  - ポインター感度 `2.00` の上限飽和やカーソル拡大との関係は [KNOWN_ISSUES.md](./KNOWN_ISSUES.md)、Mac App Store（未提出・未公開、公開 API／App Sandbox 互換性調査中）の詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください。

## 対応環境

- **対象・確認済み環境**: Apple シリコン（M シリーズ）Mac、macOS 14 以降、UGREEN M785DR（Bluetooth 接続）※実機 1 台で確認
- **先行版での未検証項目**: 別 Mac での初回導入・動作、実ログアウト・再起動・スリープをまたぐ実機動作
- **非対応・非保証**: Intel Mac、Windows、USB 受信機接続、他機種マウス（これらへの対応は約束しません）

## English Summary

- Release notes for `0.3.3 (11)` preview (`v0.3.3-preview.1`), a free MIT-licensed release line in `galaiworks/m785-control` (the release page provides the signed/notarized DMG/ZIP packages and MIT source). Both `.app` and distribution DMG have passed Apple notarization (Accepted, no issues), stapling, strict signing, and Gatekeeper checks.
- **What's fixed & verified**: Fixes double application across `line`/`point`/`fixed` axes for non-smooth vertical and horizontal wheel events. Single-Mac real hardware acceptance confirmed scroll reversal and pointer sensitivity `0.10` slowdown without offset or stutter (`0.10`–`2.00` public IOKit sensitivity factor, no coordinate warping; `2.00` may saturate on some setups).
- **Verification**: 160 automated tests (0 failures) + 3 independent tests, strict Swift + C release build, 8 languages (344 keys / 334 coverage), C strict syntax checks, ZIP SHA/`0755`/MIT checks (from stapled `.app`), and read-only DMG content/unmount checks passed. Export includes 73 product files, 7 docs, `LICENSE`, and `.gitignore` (no user data, logs, journals, keys, or internal evidence).
- **Unverified / ongoing**: Separate-Mac install/use, real logout/reboot and sleep/wake testing, and Mac App Store public API / App Sandbox investigation (unsubmitted/unpublished).
