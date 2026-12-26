import SwiftUI

public extension EnvironmentValues {
    /// Width of the presentation host, including Display Zoom and ordinary window resizing.
    @Entry var expWindowWidth: CGFloat = .infinity

    /// A segmented control typically runs out of room before the accessibility categories.
    var expUsesLargeLayout: Bool {
        dynamicTypeSize >= .xxxLarge || (expWindowWidth <= 375 && dynamicTypeSize >= .xxLarge)
    }
}

/// A vertical alternative to short segmented pickers. No item loses its label or selection state.
public struct ExpChoiceList<Value: Hashable>: View {
    private let title: String
    private let options: [Value]
    @Binding private var selection: Value
    private let label: (Value) -> String
    private let identifier: (Value) -> String

    public init(title: String, options: [Value], selection: Binding<Value>,
                label: @escaping (Value) -> String, identifier: @escaping (Value) -> String = { _ in "" }) {
        self.title = title
        self.options = options
        _selection = selection
        self.label = label
        self.identifier = identifier
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(options, id: \.self) { value in
                if value != options.first { Divider() }
                Button {
                    selection = value
                } label: {
                    HStack(spacing: 10) {
                        Text(label(value))
                            .expFont(.body, weight: selection == value ? .semibold : .regular)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ExpSymbol("checkmark", size: 20, weight: .bold)
                            .foregroundStyle(ExpCalcStyle.green)
                            .opacity(selection == value ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: ExpCalcStyle.minimumTapSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
                .accessibilityIdentifier(identifier(value))
            }
        }
        .expCard(padding: 2, horizontalPadding: 14, radius: ExpCalcStyle.mediumCardRadius)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
