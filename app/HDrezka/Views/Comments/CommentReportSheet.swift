import SwiftUI

/// The complaint about a comment: the site's five reasons, words with «Другое» (1.6.1's CommentReportSheet).
struct CommentReportSheet: View {
    var comment: Comment
    var service = CommentsService()
    @Environment(\.dismiss) private var dismiss
    @State private var reason: CommentReportReason?
    @State private var text = ""
    @State private var isSending = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("key_report_reason", selection: $reason) {
                        ForEach(CommentReportReason.allCases) { reason in
                            Text(Self.title(reason)).tag(Optional(reason))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if reason == .other {
                        TextField("key_report_message_placeholder", text: $text, axis: .vertical)
                            .lineLimit(3...6)
                    }
                } header: {
                    Text("key_report_reason")
                } footer: {
                    if let errorText {
                        Text(verbatim: errorText)
                            .foregroundStyle(Color.red)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isSending)
            .navigationTitle("key_report")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("key_cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending {
                        ProgressView()
                    } else {
                        Button("key_report_send", action: send)
                            .disabled(reason?.accepts(text) != true)
                    }
                }
            }
        }
    }

    private func send() {
        guard let reason else { return }
        isSending = true
        errorText = nil
        Task {
            defer { isSending = false }
            do {
                try await service.report(comment.id, reason: reason,
                                         text: reason == .other ? text.trimmingCharacters(in: .whitespacesAndNewlines) : "")
                presentSuccess("key_report_sent")
                dismiss()
            } catch {
                let message = (error as? VideoRefusal)?.message ?? String(localized: "key_report_error")
                errorText = message
                Platform.announce(message)
            }
        }
    }

    private static func title(_ reason: CommentReportReason) -> LocalizedStringKey {
        switch reason {
        case .obscene: "key_report_obscene"
        case .insulting: "key_report_insulting"
        case .flood: "key_report_flood"
        case .spoiler: "key_report_spoiler"
        case .other: "key_report_other"
        }
    }
}
