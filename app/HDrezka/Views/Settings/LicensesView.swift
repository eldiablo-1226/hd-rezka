import SwiftUI

/// improvement: the license texts of the open-source libraries the app ships, which their MIT licenses ask to include.
/// Third-party notices only: nothing of the original app's authorship, which was removed on purpose (SettingsView).
struct LicensesView: View {
    private let text = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        ScrollView {
            Text(verbatim: text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .micaBackground()
        .navigationTitle("key_licenses")
    }
}
