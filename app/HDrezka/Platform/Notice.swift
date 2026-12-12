import SwiftUI
#if canImport(AlertKit)
import AlertKit
#endif

/// improvement: VoiceOver reads a change that appears away from its focus, such as a footer or a slow-site line.
@MainActor
func announce(_ text: String.LocalizationValue) {
    Platform.announce(String(localized: text))
}

/// improvement: a short success toast («Скопировано», «Загрузка начата»), read by VoiceOver too.
@MainActor
func presentSuccess(_ text: String.LocalizationValue) {
    #if os(iOS)
    AlertKitAPI.present(title: String(localized: text), icon: .done, style: .iOS17AppleMusic, haptic: .success)
    #else
    NoticeCenter.shared.show(String(localized: text), kind: .success)
    #endif
    announce(text)
}

/// improvement: a failure toast that VoiceOver reads too; AlertKit's HUD isn't announced.
@MainActor
func presentFailure(_ text: String.LocalizationValue) {
    #if os(iOS)
    AlertKitAPI.present(title: String(localized: text), icon: .error, style: .iOS17AppleMusic, haptic: .error)
    #else
    NoticeCenter.shared.show(String(localized: text), kind: .failure)
    #endif
    announce(text)
}

/// improvement: the Mac's toast. macOS has no system HUD and AlertKit is iOS only, so the window shows one line with
/// a symbol (`noticeOverlay()`), which goes away by itself. A new toast replaces the one on screen.
@MainActor
final class NoticeCenter: ObservableObject {
    struct Notice: Identifiable, Equatable {
        enum Kind { case success, failure }

        let id = UUID()
        let text: String
        let kind: Kind

        var systemImage: String {
            switch kind {
            case .success: return "checkmark.circle.fill"
            case .failure: return "exclamationmark.triangle.fill"
            }
        }
    }

    static let shared = NoticeCenter()

    @Published private(set) var current: Notice?
    /// How long a toast stays; a test shortens it.
    var duration: Duration

    private var hideTask: Task<Void, Never>?

    init(duration: Duration = .seconds(2.5)) {
        self.duration = duration
    }

    func show(_ text: String, kind: Notice.Kind) {
        let notice = Notice(text: text, kind: kind)
        hideTask?.cancel()
        current = notice
        let duration = duration
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.current?.id == notice.id else { return }
            self.current = nil
        }
    }
}

private struct NoticeOverlay: ViewModifier {
    @ObservedObject var center: NoticeCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let notice = center.current {
                Label(notice.text, systemImage: notice.systemImage)
                    .labelStyle(.titleAndIcon)
                    .symbolRenderingMode(.multicolor)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    // improvement (Fluent): an acrylic capsule, lit at its edge, raised over the window.
                    .background { AcrylicBackground().clipShape(Capsule()) }
                    .elevation(Capsule(), raised: true)
                    .padding(.top, 12)
                    .id(notice.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    // Announced by presentSuccess/presentFailure; the line itself is not a stop for VoiceOver.
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .animation(DesignTokens.Motion.snappy, value: center.current)
    }
}

extension View {
    /// The window's toasts (`NoticeCenter`). Put on the root of the Mac's window; iOS shows AlertKit's HUD instead.
    @MainActor
    func noticeOverlay() -> some View {
        modifier(NoticeOverlay(center: .shared))
    }
}
