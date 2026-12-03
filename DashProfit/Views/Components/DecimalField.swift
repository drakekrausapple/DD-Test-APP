import DashProfitCore
import SwiftUI

/// Parses what a driver types: "9.50", "$9.50", "9,50" (comma decimal keypads).
enum DecimalInput {
    static func parse(_ text: String) -> Decimal? {
        var cleaned = text.replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        if cleaned.contains(",") {
            cleaned = cleaned.contains(".") ? cleaned.replacingOccurrences(of: ",", with: "") : cleaned.replacingOccurrences(of: ",", with: ".")
        }
        return DecimalMath.parse(cleaned)
    }

    /// Plain, ungrouped text for editing ("9.5", "1250").
    static func editText(_ value: Decimal, fractionDigits: Int) -> String {
        "\(DecimalMath.round(value, scale: fractionDigits))"
    }
}

/// A text field bound to a `Decimal`. Invalid text keeps the last valid value.
struct DecimalField: View {
    var title: String
    @Binding var value: Decimal
    var prefix: String = ""
    var suffix: String = ""
    var fractionDigits: Int = 2
    var range: ClosedRange<Decimal>? = nil

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if !prefix.isEmpty { Text(prefix).foregroundStyle(.secondary) }
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
                .focused($focused)
                .monospacedDigit()
            if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
        }
        .onAppear { text = format(value) }
        .onChange(of: value) { _, newValue in
            if !focused { text = format(newValue) }
        }
        .onChange(of: text) { _, newText in
            guard var parsed = DecimalInput.parse(newText) else { return }
            if let range { parsed = DecimalMath.clamp(parsed, range.lowerBound, range.upperBound) }
            if parsed != value { value = parsed }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { text = format(value) }
        }
    }

    private func format(_ value: Decimal) -> String {
        DecimalInput.editText(value, fractionDigits: fractionDigits)
    }
}

/// Optional decimal: empty text means "not known".
struct OptionalDecimalField: View {
    var title: String
    @Binding var value: Decimal?
    var prefix: String = ""
    var suffix: String = ""
    var placeholder: String = "—"
    var fractionDigits: Int = 2
    var highlight = false

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(title)
            if highlight {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.consider)
                    .accessibilityLabel("Check this value")
            }
            Spacer()
            if !prefix.isEmpty { Text(prefix).foregroundStyle(.secondary) }
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
                .focused($focused)
                .monospacedDigit()
            if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
        }
        .onAppear { text = value.map(format) ?? "" }
        .onChange(of: text) { _, newText in
            let trimmed = newText.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if value != nil { value = nil }
            } else if let parsed = DecimalInput.parse(trimmed), parsed != value {
                value = parsed
            }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { text = value.map(format) ?? "" }
        }
    }

    private func format(_ value: Decimal) -> String {
        DecimalInput.editText(value, fractionDigits: fractionDigits)
    }
}
