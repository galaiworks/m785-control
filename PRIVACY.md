# M785 Control プライバシーとデータ取り扱い

> `0.3.3 (11)` 先行版（`v0.3.3-preview.1`）のプライバシーとデータ取り扱い方針です（無料・MIT License、課金・広告・サブスクリプションなし。署名・公証済みの DMG / ZIP および MIT License のソースコードの入手先は `galaiworks/m785-control` の [配布ページ](https://github.com/galaiworks/m785-control/releases/tag/v0.3.3-preview.1) です）。

本アプリは独立開発の非公式ユーティリティです。メーカー製アプリ本体・他社ソースコード・他社資料は同梱せず、外部パッケージ依存もありません。

## データの扱いと通信

- **完全ローカル動作・無通信**: 設定や復旧記録はお使いの Mac 内にのみ保存されます。外部サーバーへのネットワーク通信、クラウド同期、アナリティクス（利用状況の収集・送信）、第三者へのデータ送信は一切行いません。
- **配布物・公開ソースの分離**: 公開ソース一式および配布物には、実ユーザーの設定、診断ログ、復旧ジャーナル、証明書、秘密鍵、内部証跡を含めません。
- **収集・保存しない情報**: 通常のキーボード文字入力内容（入力本文）、画面の表示内容、MAC アドレス、シリアル番号は収集・保存しません。

## 権限への同意と利用目的

- **対象範囲の明示**: アクセシビリティと入力監視の 2 権限への同意は、Mac 全体の入力を扱うことに関わります。本アプリでは対象マウスからの入力を識別して割り当てた操作を実行する目的のみにこれら 2 権限を使用し、通常のキーボード入力本文の記録や外部送信は行いません。
- **本人許可と任意有効化**: 初回起動時はボタン変換がオフです。現在の外部配布版では、利用者本人が 2 権限を許可し、アプリ内で変換を有効化するまで動作しません。ログイン時起動と前回状態の復元も本人による任意設定です。
- **Mac App Store 版について**: Mac App Store 版で同じ権限フローが使えるかは調査中・未検証です（詳細は [DISTRIBUTION.md](./DISTRIBUTION.md) を参照してください）。

## ローカルに保持する情報と共有時の注意

- **診断履歴（メモリのみ）**: 動作確認用の診断履歴はメモリ上に最大 200 件まで保持され、外部送信はしません。
- **ポインター復旧ジャーナル（`pointer-recovery.json`）**: ポインター感度変更後に元値へ安全に復元するため、同一起動（boot）中の対象デバイス識別子（RegistryID）や変更前・適用後の設定値などの復旧記録を、お使いの Mac 内に 1 ファイルのみ保存します。記録量には上限（最大 4 サービス／最大 4096 バイト）を設けており、外部送信はしません。復元の失敗や競合が発生した際の状態確認にも使用します。
- **設定ファイル（JSON）**: 保存設定や書き出した JSON には、アプリ別設定で選択したアプリのファイルパスが含まれる場合があります。第三者へ共有する前に内容を確認してください。

## 削除手順

1. アプリ内で「ログイン時起動」をオフにします。
2. メニューバー等の明示的な終了（Quit）メニューからアプリを終了します。終了時にポインター設定の復元失敗が表示された場合は、macOS のシステム設定等でポインター速度を確認してください。
3. macOS のシステム設定で、アクセシビリティと入力監視の権限を解除します。
4. 「アプリケーション」フォルダの `M785Control.app` をゴミ箱へ移します。
5. 保存設定ファイルと復旧ジャーナル（`pointer-recovery.json`）を任意で削除したい場合は、**アプリの終了と復元が完了していることを確認してから**手動で削除してください。アプリの動作中に復旧ジャーナルを削除しないでください。

## English Summary

- Privacy policy for `0.3.3 (11)` preview (`v0.3.3-preview.1`, free/MIT, no ads or subscriptions, no vendor code/docs or external package dependencies; signed/notarized DMG/ZIP packages and MIT source are provided via the `galaiworks/m785-control` release page).
- Runs 100% locally with zero network requests, cloud sync, analytics, or third-party transmission. Public exports exclude user configs, diagnostic logs, recovery journals, certificates, private keys, and internal evidence.
- Never collects or stores regular keyboard text input, screen content, MAC addresses, or serial numbers. Accessibility and Input Monitoring involve system-wide input access, but external builds use them solely to identify the target mouse and trigger mapped actions (conversion starts off; launch-at-login/restore are opt-in; Mac App Store flow compatibility is under investigation).
- Diagnostic history stays in memory only (max 200 entries). A local recovery journal (`pointer-recovery.json`, single file on this Mac, capped at 4 services / 4096 bytes) records same-boot target RegistryID and original/applied pointer values for safe restoration. Settings JSON may include selected app paths—review before sharing.
- Uninstall by disabling launch-at-login, quitting explicitly (verify pointer settings on restore errors), revoking both permissions, trashing `M785Control.app`, and optionally deleting settings and `pointer-recovery.json` only after confirming exit and restoration (never while running).
