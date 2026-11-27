import AppKit
import SwiftUI

extension View {
    /// Liquid Glass (macOS 26+) in `shape`, or a frosted material on older
    /// systems and toolchains, so the app still builds and looks right there.
    ///
    /// - Parameters:
    ///   - tint: an optional colour mixed into the glass.
    ///   - interactive: whether the glass reacts to the pointer (cards do; pills don't).
    @ViewBuilder
    func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            materialBackground(shape)
        }
        #else
        materialBackground(shape)
        #endif
    }

    /// Glass for small floating controls (search box, tabs, hints). Plain glass
    /// over a white window is nearly white itself, so this mixes in a little of
    /// the text colour (grey in light mode, light in dark mode) and adds an edge
    /// and a soft shadow, so the control stands out on any background.
    func controlGlass<S: Shape>(_ shape: S) -> some View {
        readableBacking(shape, opacity: 0.6)
            .liquidGlass(shape, tint: Color.primary.opacity(0.08))
            .overlay(shape.stroke(Color.primary.opacity(0.16), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }

    /// A semi-solid layer in the window background colour (dark grey in dark
    /// mode, light grey in light mode) between the glass and the content.
    ///
    /// Glass takes on whatever is behind the strip, so in dark mode white text
    /// over a light window behind became white on light grey. This layer gives
    /// text a background that always matches its colour scheme, while the glass
    /// still shows at the edges.
    ///
    /// - Parameter opacity: how solid the layer is; higher means more contrast, less glass.
    func readableBacking<S: Shape>(_ shape: S, opacity: Double) -> some View {
        background(Color(nsColor: .windowBackgroundColor).opacity(opacity), in: shape)
    }

    /// The pre-glass look: a frosted backing with a hairline edge.
    func materialBackground<S: Shape>(_ shape: S) -> some View {
        background(VisualEffect().clipShape(shape))
            .overlay(shape.stroke(Color.primary.opacity(0.1), lineWidth: 0.5))
    }
}

/// The frosted background used by Spotlight-style panels (pre-macOS 26 fallback).
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
