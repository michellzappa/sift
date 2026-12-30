import SwiftUI
import UniformTypeIdentifiers

// Send to Sift: the Share sheet's page, on the Mac (SiftShare) and on the
// iPhone (prototypes/ios-deck/Share). Each target says what Keep and Follow do.

/// What another app shared: one web address, with a title when it has one.
struct SharedLink: Equatable, Sendable {
    var url: URL
    var title: String

    /// The first web address in what was shared: a link, or one inside a text
    /// (Instagram and TikTok share a sentence with the link in it).
    @MainActor static func read(_ context: NSExtensionContext?) async -> SharedLink? {
        let items = (context?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        for item in items {
            let title = (item.attributedTitle?.string ?? item.attributedContentText?.string ?? "")
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                if let url = await load(URL.self, provider), isWeb(url) { return SharedLink(url: url, title: clean(title)) }
            }
            for provider in item.attachments ?? [] where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                if let text = await load(String.self, provider), let url = firstLink(text) { return SharedLink(url: url, title: clean(title)) }
            }
            if let url = firstLink(title) { return SharedLink(url: url, title: "") }
        }
        return nil
    }

    @MainActor private static func load<T: _ObjectiveCBridgeable & Sendable>(_ type: T.Type, _ provider: NSItemProvider) async -> T?
        where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: type) { @Sendable value, _ in done.resume(returning: value) }
        }
    }

    static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host()?.isEmpty == false }

    static func firstLink(_ text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first(where: isWeb)
    }

    /// One line, without a link in it.
    private static func clean(_ title: String) -> String {
        guard firstLink(title) == nil else { return "" }
        return String(title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(300))
    }
}

struct ShareView: View {
    /// nil while the link loads.
    let load: () async -> SharedLink?
    /// Each returns what to say, or nil when it did not work.
    let keep: (SharedLink) -> String?
    let follow: (SharedLink) -> String?
    let close: () -> Void

    @State private var link: SharedLink?
    @State private var loaded = false
    @State private var done: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Sift").font(.headline)
                Spacer()
                Button("Cancel", role: .cancel, action: close)
            }
            if let done {
                Text(done).font(.body)
            } else if let link {
                VStack(alignment: .leading, spacing: 4) {
                    if !link.title.isEmpty { Text(link.title).font(.body.weight(.semibold)).lineLimit(3) }
                    Text(link.url.host() ?? "").font(.callout).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Button { finish(keep(link)) } label: { Text("Keep").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    Button { finish(follow(link)) } label: { Text("Follow This Site").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            } else if loaded {
                Text("No web link to save here.").foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .task {
            link = await load()
            loaded = true
        }
    }

    private func finish(_ message: String?) {
        done = message ?? "Sift could not save this link."
        Task {
            try? await Task.sleep(for: .seconds(message == nil ? 2.5 : 1))
            close()
        }
    }
}
