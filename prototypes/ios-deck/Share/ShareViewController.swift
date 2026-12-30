import SwiftUI
import UIKit

/// Share > Sift on the iPhone. Keep puts the link in your Mac's library;
/// Follow asks your Mac to follow the site. Nothing goes to a server.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let context = extensionContext
        let view = ShareView(
            load: { await SharedLink.read(context) },
            keep: { ShareInbox.keep(url: $0.url.absoluteString, title: $0.title) ? Self.sent("Kept.") : nil },
            follow: { ShareInbox.follow($0.url.absoluteString) ? Self.sent("Your Mac will look for its feed.") : nil },
            close: { context?.completeRequest(returningItems: nil) })
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        self.view.backgroundColor = .systemBackground
        self.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
        ])
        host.didMove(toParent: self)
        sheetPresentationController?.detents = [.medium()]
    }

    private static func sent(_ message: String) -> String {
        ShareInbox.deliver()
        return ShareInbox.defaults?.data(forKey: ShareInbox.bookmarkKey) == nil
            ? "Saved on this iPhone. Open Sift and choose its iCloud Drive folder to send it to your Mac." : message
    }
}
