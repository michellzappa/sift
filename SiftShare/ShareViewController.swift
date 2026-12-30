import AppKit
import SwiftUI

/// Share > Sift on the Mac. The extension is sandboxed and holds no data: it
/// hands the link to the app as sift://keep or sift://subscribe
/// (AppModel.subscribe), without bringing Sift to the front.
final class ShareViewController: NSViewController {
    override func loadView() {
        let context = extensionContext
        let host = NSHostingView(rootView: ShareView(
            load: { await SharedLink.read(context) },
            keep: { Self.send("keep", $0) ? "Kept." : nil },
            follow: { Self.send("subscribe", $0) ? "Sift is looking for its feed." : nil },
            close: { context?.completeRequest(returningItems: nil) })
            .frame(width: 380))
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        view = host
    }

    private static func send(_ action: String, _ link: SharedLink) -> Bool {
        var c = URLComponents()
        c.scheme = "sift"
        c.host = action
        c.queryItems = [URLQueryItem(name: "url", value: link.url.absoluteString), URLQueryItem(name: "title", value: link.title)]
        // URLComponents leaves "+" as it is; the app must not read it as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = c.url, NSWorkspace.shared.urlForApplication(toOpen: url) != nil else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration)
        return true
    }
}
