import AppKit
import M785Core
import M785Input
import SwiftUI

/// アプリ内で利用するウィンドウ識別子。
enum AppWindowID {
    static let settings = "settings"
}

/// 濃紺と青緑を基調とした M785 Control のカラー・外観定義。
enum M785Theme {
    static let deepNavy = Color(red: 0.06, green: 0.12, blue: 0.20)
    static let slateNavy = Color(red: 0.11, green: 0.19, blue: 0.29)
    static let tealAccent = Color(red: 0.07, green: 0.56, blue: 0.56)
    static let brightTeal = Color(red: 0.13, green: 0.72, blue: 0.70)
    static let warningAmber = Color(red: 0.85, green: 0.54, blue: 0.12)
    static let dangerRed = Color(red: 0.78, green: 0.22, blue: 0.24)
    static let cardBorder = Color.primary.opacity(0.10)
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
}

/// 統一された余白と枠線を持つカードコンテナ装飾。
struct M785CardModifier: ViewModifier {
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(M785Theme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(M785Theme.cardBorder, lineWidth: 1)
            )
    }
}

extension View {
    /// 設定画面共通のカードスタイルを適用する。
    func m785Card(padding: CGFloat = 16) -> some View {
        modifier(M785CardModifier(padding: padding))
    }
}

/// ウィンドウを閉じてもメニューバー常駐を継続するための AppDelegate。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// アプリ起動完了時に実行するコールバック
    var onLaunch: (() -> Void)?

    /// アプリ起動完了を検知して起動フックを実行する
    func applicationDidFinishLaunching(_ notification: Notification) {
        onLaunch?()
    }
    /// 最後のウィンドウを閉じてもアプリを終了しない。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// ウィンドウクローズ時にアプリを終了させず、常駐状態を維持する。
    func windowWillClose(_ notification: Notification) {
        // メニューバーから再表示できるよう常駐を維持する。
    }
}

/// M785 Control のエントリーポイント。InputEngine を1つ生成し AppModel へ注入する。
@main
@MainActor
struct M785ControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel

    init() {
        let engine = InputEngine()
        let appModel = AppModel(engine: engine)
        _model = StateObject(wrappedValue: appModel)
        // アプリ起動完了フックへセッション開始処理を結線する
        appDelegate.onLaunch = { [appModel] in
            Task { @MainActor in
                await appModel.startAppSessionIfNeeded()
            }
        }
    }

    var body: some Scene {
        WindowGroup("M785 Control", id: AppWindowID.settings) {
            MainSettingsView(model: model)
                .environment(\.locale, Locale(identifier: model.language.rawValue))
                .id(model.language)
                .frame(minWidth: 880, minHeight: 620)
        }
        .defaultSize(width: 980, height: 680)

        MenuBarExtra {
            MenuBarContentView(model: model)
                .environment(\.locale, Locale(identifier: model.language.rawValue))
                .id(model.language)
        } label: {
            Label(
                "M785 Control",
                systemImage: model.settings.enabled && model.isEngineRunning
                    ? "computermouse.fill"
                    : "computermouse"
            )
        }
        .menuBarExtraStyle(.menu)
    }
}

/// メニューバーから設定ウィンドウ再表示・有効化/一時停止・終了を行うメニュー。
struct MenuBarContentView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("M785 Control — \(statusText)")
        Text(L10n.text("機器: \(model.diagnostics.deviceConnected ? L10n.text("M785DR 接続中") : L10n.text("未接続"))"))

        // メニューバーから表示言語を切り替えるサブメニュー
        Menu(L10n.text("表示言語")) {
            ForEach(AppLanguage.allCases, id: \.id) { language in
                Button {
                    model.setLanguage(language)
                } label: {
                    if model.language == language {
                        Label(language.nativeName, systemImage: "checkmark")
                    } else {
                        Text(language.nativeName)
                    }
                }
            }
        }

        Divider()

        Button(L10n.text("設定を開く")) {
            NSApplication.shared.activate(ignoringOtherApps: true)
            openWindow(id: AppWindowID.settings)
        }

        if model.settings.enabled {
            Button(L10n.text("変換を一時停止")) {
                Task {
                    await model.setEnabled(false)
                }
            }
        } else {
            Button(L10n.text("変換を有効にする")) {
                Task {
                    await model.setEnabled(true)
                }
            }
        }

        Divider()

        Button(L10n.text("終了")) {
            model.shutdown()
            NSApplication.shared.terminate(nil)
        }
    }

    /// メニュー先頭に表示する現在の動作状態テキスト。
    private var statusText: String {
        if model.settings.enabled && model.isEngineRunning {
            return L10n.text("変換有効")
        }
        if model.isEngineRunning {
            return L10n.text("入力確認中（変換オフ）")
        }
        return model.diagnostics.state.title
    }
}
