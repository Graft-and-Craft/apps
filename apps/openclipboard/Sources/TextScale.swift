import AppKit

/// How big the strip's text is: cards, the control bar and the preview all
/// scale by this, and cards grow with it so the same amount of text fits.
///
/// Changed with A− / A+ in the bar or ⌘− / ⌘+ (⌘0 resets) while the strip is
/// open, and saved in preferences (`textScale`).
@MainActor
final class TextScale: ObservableObject {
    static let shared = TextScale()

    static let range: ClosedRange<CGFloat> = 0.8...1.6
    static let step: CGFloat = 0.1
    static let defaultsKey = "textScale"

    @Published private(set) var value: CGFloat
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.value = Self.load(from: defaults)
    }

    /// The saved scale, or 1 (100%) when none is saved. Out-of-range values are clamped.
    static func load(from defaults: UserDefaults) -> CGFloat {
        let saved = defaults.double(forKey: defaultsKey)  // 0 when missing
        return saved == 0 ? 1 : clamped(CGFloat(saved))
    }

    /// Rounded to the nearest 10% and kept within `range`, so repeated steps
    /// never drift to 1.2999999.
    static func clamped(_ scale: CGFloat) -> CGFloat {
        let rounded = (scale * 10).rounded() / 10
        return min(max(rounded, range.lowerBound), range.upperBound)
    }

    var canGrow: Bool { value < Self.range.upperBound }
    var canShrink: Bool { value > Self.range.lowerBound }
    /// e.g. "120%".
    var percentLabel: String { "\(Int((value * 100).rounded()))%" }

    func bigger() { set(value + Self.step) }
    func smaller() { set(value - Self.step) }
    func reset() { set(1) }

    func set(_ scale: CGFloat) {
        let next = Self.clamped(scale)
        guard next != value else { return }
        value = next
        defaults.set(Double(next), forKey: Self.defaultsKey)
    }
}
