import SwiftUI

/// The reader's scroll view, shared by the Mac and the phone: opens where you
/// stopped and reports where you are (Storage/Places.swift).
struct ReaderScroll<Content: View>: View {
    /// Where to open, 0 to 1; nil for the top.
    let place: Double?
    /// False while the text still loads: a place in half a text is wrong.
    var ready = true
    /// Called when you stop scrolling, and when the reader closes.
    let onPlace: (Double) -> Void
    /// 0 to 1 while you scroll, for a progress bar.
    var progress: Binding<Double>? = nil
    @ViewBuilder let content: Content

    @State private var frame: CGRect = .zero
    @State private var viewport: CGFloat = 0
    /// The place to go to, until it is reached and the pictures have loaded.
    @State private var target: Double?
    @State private var started: Date?
    @State private var moved: Date?
    /// You scrolled: only then is there a place to remember.
    @State private var scrolled = false

    /// Pictures that load push the text down; the place holds for this long.
    private static var settle: TimeInterval { 4 }

    private var room: CGFloat { frame.height - viewport }
    private var fraction: Double { room > 1 ? min(max(-frame.minY / room, 0), 1) : 0 }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content
                    .id("text")
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("reader")) } action: { new in
                        let old = frame
                        frame = new
                        changed(from: old, proxy)
                    }
            }
            .coordinateSpace(.named("reader"))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0; restore(proxy) }
            .onChange(of: ready, initial: true) { _, ready in
                guard ready, started == nil else { return }
                started = Date()
                target = place
                restore(proxy)
            }
            // The place, once you stop for a moment.
            .task(id: (fraction * 200).rounded()) {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { save() }
            }
            .onDisappear(perform: save)
        }
    }

    private func changed(from old: CGRect, _ proxy: ScrollViewProxy) {
        progress?.wrappedValue = fraction
        if target != nil, let started {
            if Date().timeIntervalSince(started) > Self.settle {
                target = nil
            } else if abs(old.height - frame.height) > 1 {
                restore(proxy)
                return
            } else if let target, let moved, Date().timeIntervalSince(moved) > 0.4, abs(fraction - target) > 0.01 {
                // The text did not grow, so you scrolled: let go.
                self.target = nil
            }
        }
        if target == nil, started != nil, abs(old.height - frame.height) <= 1, abs(old.minY - frame.minY) > 1 { scrolled = true }
    }

    private func restore(_ proxy: ScrollViewProxy) {
        guard let target, room > 1 else { return }
        moved = Date()
        // The same point of the text and of the window meet: exactly `fraction`.
        proxy.scrollTo("text", anchor: UnitPoint(x: 0, y: target))
    }

    private func save() {
        guard scrolled, ready, room > viewport * 0.5 else { return }
        onPlace(fraction)
    }
}
