import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        MainActor.assumeIsolated { Updater.shared.checkOnLaunch() }
        DispatchQueue.global(qos: .utility).async { GifEncoder.pruneProxies() }
        MainActor.assumeIsolated { warnIfNotInstalled() }
    }

    // Load the previous session (offered on the start screen) before any launch files open.
    func applicationWillFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { AppState.shared.offerSession() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppState.shared.session.save(AppState.shared) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in AppState.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct VNEGifMakerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var state = AppState.shared

    init() {
        // Headless mode for scripting/tests: VNEGifMaker --cli <video> [start] [duration]
        let a = CommandLine.arguments
        if a.count >= 4, a[1] == "--cli" || a[1] == "--preview-frame" {
            CLI.run(Array(a.dropFirst(2)), previewFrame: a[1] == "--preview-frame")
        }
    }

    var body: some Scene {
        Window(Brand.name, id: "main") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 920, minHeight: 580)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("Giới thiệu \(Brand.name)") { showAbout() }
                Button("Kiểm tra cập nhật…") { Task { await Updater.shared.check(userInitiated: true) } }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Hoàn tác") {
                    // While typing in a field, ⌘Z belongs to the field.
                    if NSApp.keyWindow?.firstResponder is NSText {
                        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                    } else { state.undo() }
                }
                .keyboardShortcut("z")
                .disabled(!state.canUndo && !(NSApp.keyWindow?.firstResponder is NSText))
                Button("Làm lại") {
                    if NSApp.keyWindow?.firstResponder is NSText {
                        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                    } else { state.redo() }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!state.canRedo && !(NSApp.keyWindow?.firstResponder is NSText))
            }
            CommandGroup(replacing: .newItem) {
                Button("Thêm video…") { state.openPanel() }
                    .keyboardShortcut("o")
                Button("Lấy thêm đoạn từ video này") { state.addSegmentFromSelected() }
                    .keyboardShortcut("d")
                    .disabled(state.selected == nil)
                Divider()
                Button("Xuất GIF…") { state.export() }
                    .keyboardShortcut("e")
                    .disabled(state.clips.isEmpty || state.isEncoding)
            }
        }
    }
}

/// Standard About panel with the author credit.
@MainActor
func showAbout() {
    let credits = NSMutableAttributedString()
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    credits.append(NSAttributedString(string: "Tác giả: \(Brand.author) – \(Brand.team)\n", attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: NSColor.labelColor, .paragraphStyle: center,
    ]))
    credits.append(NSAttributedString(string: "Công cụ nội bộ tạo ảnh GIF thumbnail cho VnExpress.\nMã hoá bằng FFmpeg (GPL) và dav1d.", attributes: [
        .font: NSFont.systemFont(ofSize: 11),
        .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center,
    ]))
    NSApp.orderFrontStandardAboutPanel(options: [
        .applicationName: Brand.name,
        .credits: credits,
    ])
    NSApp.activate(ignoringOtherApps: true)
}

/// Opened straight from the .dmg (or a quarantined copy macOS runs from a hidden place):
/// it works, but can't update itself and is gone once the disk image is ejected.
@MainActor
func warnIfNotInstalled() {
    let path = Bundle.main.bundlePath
    guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return }
    let a = NSAlert()
    a.messageText = "Hãy chép app vào thư mục Applications"
    a.informativeText = "Bạn đang mở \(Brand.name) ngay trong ổ đĩa cài đặt (.dmg), nên app không tự cập nhật được và sẽ mất khi đóng ổ đĩa.\n\nThoát app, kéo biểu tượng app vào thư mục Applications rồi mở lại từ đó."
    a.addButton(withTitle: "Mở thư mục Applications")
    a.addButton(withTitle: "Để sau")
    if a.runModal() == .alertFirstButtonReturn {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
    }
}
