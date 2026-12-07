import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - Ranges derived from TapMouseCore clamps

/// UI ranges for the numeric tuning controls.
///
/// Every range is *derived from the TapMouseCore clamp* instead of being a second, hand-maintained
/// copy of the same numbers: the clamp is probed with values far outside its bounds and the accepted
/// range is whatever the Core returns. A Core clamp change therefore changes the UI range at the same
/// time, so a value edited in the UI can never be silently re-clamped on the next launch.
enum TuningRange {
    /// Far outside every Core clamp (all clamps are within ±2000).
    private static let probe = 1_000_000

    /// Asks a Core clamp what it does to extreme values, which is exactly the range the Core accepts.
    static func derived(_ clamp: (Int) -> Int) -> ClosedRange<Int> {
        let lower = clamp(-probe)
        let upper = clamp(probe)
        // Compiled into the app target so a broken/hardcoded range is caught in Debug builds.
        assert(lower <= upper, "Core clamp produced an inverted range \(lower)...\(upper)")
        assert(clamp(lower) == lower && clamp(upper) == upper, "Core clamp is not idempotent at its bounds")
        return lower ... max(lower, upper)
    }

    // MARK: Mouse

    static var tapActionDelayMS: ClosedRange<Int> {
        derived { HoldComboTiming(tapActionDelayMS: $0).tapActionDelayMS }
    }

    static var doubleClickWindowMS: ClosedRange<Int> {
        derived { ButtonActionTiming(doubleClickWindowMS: $0).doubleClickWindowMS }
    }

    static func minimumDoubleClickIntervalMS(doubleClickWindowMS: Int) -> ClosedRange<Int> {
        derived {
            ButtonActionTiming(
                doubleClickWindowMS: doubleClickWindowMS,
                minimumDoubleClickIntervalMS: $0
            ).minimumDoubleClickIntervalMS
        }
    }

    static var scrollLineCount: ClosedRange<Int> {
        derived(MouseScrollSettings.clampedLineCount)
    }

    static var scrollPixelCount: ClosedRange<Int> {
        derived(MouseScrollSettings.clampedPixelCount)
    }

    // MARK: Trackpad

    static var rawSwipeDistancePermille: ClosedRange<Int> {
        derived { TrackpadTuningSettings(rawSwipeDistancePermille: $0).rawSwipeDistancePermille }
    }

    static var rawSwipeOneShotWindowMS: ClosedRange<Int> {
        derived { TrackpadTuningSettings(rawSwipeOneShotWindowMS: $0).rawSwipeOneShotWindowMS }
    }

    static var touchEndDebounceMS: ClosedRange<Int> {
        derived { TrackpadTuningSettings(touchEndDebounceMS: $0).touchEndDebounceMS }
    }

    static var tapMovementThresholdPermille: ClosedRange<Int> {
        derived { TrackpadTuningSettings(tapMovementThresholdPermille: $0).tapMovementThresholdPermille }
    }

    /// Names used by the consistency check in `TapMouseAppTests`.
    static var namedRanges: [(name: String, range: ClosedRange<Int>, defaultValue: Int)] {
        [
            ("holdCombo.tapActionDelayMS", tapActionDelayMS, HoldComboTiming().tapActionDelayMS),
            ("buttonActions.doubleClickWindowMS", doubleClickWindowMS, ButtonActionTiming.default.doubleClickWindowMS),
            (
                "buttonActions.minimumDoubleClickIntervalMS",
                minimumDoubleClickIntervalMS(doubleClickWindowMS: TuningRange.doubleClickWindowMS.upperBound),
                ButtonActionTiming.default.minimumDoubleClickIntervalMS
            ),
            ("mouseScroll.verticalScrollLines", scrollLineCount, MouseScrollSettings.default.verticalScrollLines),
            ("mouseScroll.verticalScrollPixels", scrollPixelCount, MouseScrollSettings.default.verticalScrollPixels),
            ("mouseScroll.horizontalActionPixels", scrollPixelCount, MouseScrollSettings.default.horizontalActionPixels),
            ("trackpad.rawSwipeDistancePermille", rawSwipeDistancePermille, TrackpadTuningSettings.default.rawSwipeDistancePermille),
            ("trackpad.rawSwipeOneShotWindowMS", rawSwipeOneShotWindowMS, TrackpadTuningSettings.default.rawSwipeOneShotWindowMS),
            ("trackpad.touchEndDebounceMS", touchEndDebounceMS, TrackpadTuningSettings.default.touchEndDebounceMS),
            (
                "trackpad.tapMovementThresholdPermille",
                tapMovementThresholdPermille,
                TrackpadTuningSettings.default.tapMovementThresholdPermille
            )
        ]
    }
}

// MARK: - Number Input Field

/// Outcome of committing the text of a `DebouncedIntField`.
enum DebouncedIntCommit: Equatable {
    /// The text holds no usable number: keep it as typed, leave the model untouched.
    case invalid
    /// The text parses to the value the model already holds.
    case unchanged
    /// The text parses to a new (already clamped) value.
    case value(Int)
}

/// Parses the trimmed field text as a whole number. Returns `nil` when the text is not an integer
/// (empty, letters, decimals like `1.5`, or a value larger than `Int`), so callers never trap and
/// never commit a different number than the one the user typed.
func parseDebouncedInt(text: String) -> Int? {
    Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
}

func clampDebouncedInt(_ value: Int, to range: ClosedRange<Int>) -> Int {
    min(max(value, range.lowerBound), range.upperBound)
}

func debouncedIntCommit(text: String, range: ClosedRange<Int>, current: Int) -> DebouncedIntCommit {
    guard let number = parseDebouncedInt(text: text) else {
        return .invalid
    }
    let clamped = clampDebouncedInt(number, to: range)
    return clamped == current ? .unchanged : .value(clamped)
}

func parseAndClampDebouncedInt(text: String, range: ClosedRange<Int>, fallback: Int) -> Int {
    switch debouncedIntCommit(text: text, range: range, current: fallback) {
    case .invalid:
        // Backward-compatible convenience for callers that pass a value with a unit suffix
        // ("40 ms"): parse the leading token strictly instead of stripping every non-digit.
        let leadingToken = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .first
            .map(String.init)
        guard let leadingToken, let number = Int(leadingToken) else {
            return fallback
        }
        return clampDebouncedInt(number, to: range)
    case .unchanged:
        return fallback
    case let .value(value):
        return value
    }
}

func shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: Bool) -> Bool {
    hasPendingWorkItem
}

/// Text field + stepper for an integer setting.
///
/// Typing never gets overwritten: the model is committed on submit/blur (and after a typing pause),
/// the *text* is only rewritten from the model while the field is not focused, and invalid
/// intermediate text (empty/letters) is kept as typed without trapping.
struct DebouncedIntField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    var suffix: String?

    @State private var text: String = ""
    @State private var showsValidationHint = false
    @FocusState private var isFocused: Bool
    @State private var debounceWorkItem: DispatchWorkItem?

    var body: some View {
        AppzSettingsRow(title: title) {
            HStack(alignment: .center, spacing: AppzSettingsMetrics.rowSpacing) {
                VStack(alignment: .trailing, spacing: AppzSettingsMetrics.rowSpacing) {
                    TextField("", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 58)
                        .multilineTextAlignment(.trailing)
                        .focused($isFocused)
                        .accessibilityLabel(Text(title))
                        .accessibilityValue(Text("\(value)"))
                        .onSubmit {
                            commitValue(rewriteText: false)
                        }
                        .onChange(of: isFocused) { _, focused in
                            if focused {
                                scheduleDebouncedCommit()
                            } else {
                                commitValue(rewriteText: true)
                            }
                        }
                        .onChange(of: text) {
                            guard isFocused else { return }
                            showsValidationHint = false
                            scheduleDebouncedCommit()
                        }

                    if showsValidationHint {
                        Text("Nhập số nguyên")
                            .font(AppzSettingsMetrics.captionFont)
                            .foregroundColor(.orange)
                            .accessibilityLabel(Text("Số không hợp lệ: nhập số nguyên"))
                    }
                }
                if let suffix {
                    Text(suffix)
                        .font(AppzSettingsMetrics.captionFont)
                        .foregroundColor(.secondary)
                        .frame(width: 20, alignment: .leading)
                }
                Stepper("", value: Binding(
                    get: { value },
                    set: { newVal in
                        debounceWorkItem?.cancel()
                        debounceWorkItem = nil
                        showsValidationHint = false
                        value = newVal
                        text = "\(newVal)"
                    }
                ), in: range, step: step)
                    .labelsHidden()
                    .accessibilityLabel(Text("Bộ tăng giảm \(title)"))
            }
        }
        .onAppear {
            text = "\(value)"
        }
        .onDisappear {
            if shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: debounceWorkItem != nil) {
                commitValue(rewriteText: false)
            } else {
                debounceWorkItem?.cancel()
            }
        }
        .onChange(of: value) { _, newValue in
            if !isFocused {
                text = "\(newValue)"
            }
        }
    }

    private func scheduleDebouncedCommit() {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem {
            commitValue(rewriteText: false)
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: item)
    }

    /// - Parameter rewriteText: pass `true` only when the field is (becoming) unfocused, so the text
    ///   is normalized to the model value; while focused the user's text is never replaced.
    private func commitValue(rewriteText: Bool) {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        let shouldRewrite = rewriteText || !isFocused

        switch debouncedIntCommit(text: text, range: range, current: value) {
        case .invalid:
            // Never commit a different number: keep the text as typed and explain what is wrong.
            showsValidationHint = true
        case .unchanged:
            showsValidationHint = false
            if shouldRewrite {
                text = "\(value)"
            }
        case let .value(committed):
            showsValidationHint = false
            value = committed
            if shouldRewrite {
                text = "\(committed)"
            }
        }
    }
}
