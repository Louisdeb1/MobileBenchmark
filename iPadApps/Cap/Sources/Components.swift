import SwiftUI

/// Rounded container used by every dashboard tile.
struct Panel<Content: View>: View {
    var title: String?
    var symbol: String?
    var tint: Color = .accentColor
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(spacing: 8) {
                    if let symbol {
                        Image(systemName: symbol).foregroundStyle(tint)
                    }
                    Text(title).font(.headline)
                    Spacer(minLength: 0)
                }
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct ProgressRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(duration: 0.5), value: progress)
    }
}

struct IconBadge: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct MetricTile: View {
    var title: String
    var value: String
    var symbol: String
    var color: Color
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color)
            Text(value)
                .font(.title2.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Grid of SF Symbols to pick an icon.
struct SymbolPicker: View {
    @Binding var selection: String
    var color: Color
    var symbols: [String]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(symbols, id: \.self) { symbol in
                Button {
                    selection = symbol
                } label: {
                    Image(systemName: symbol)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .background(selection == symbol ? color.opacity(0.25) : Color.secondary.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(selection == symbol ? color : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ColorPickerRow: View {
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Palette.colors.indices, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    Circle()
                        .fill(Palette.color(index).gradient)
                        .frame(width: 30, height: 30)
                        .overlay(
                            Circle().strokeBorder(.white, lineWidth: selection == index ? 3 : 0)
                        )
                        .shadow(color: selection == index ? Palette.color(index).opacity(0.6) : .clear, radius: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Palette.names[index])
            }
        }
    }
}

enum SymbolSets {
    static let habits = ["drop.fill", "figure.run", "figure.walk", "bed.double.fill", "book.fill", "brain.head.profile",
                         "leaf.fill", "dumbbell.fill", "fork.knife", "pills.fill", "music.note", "pencil",
                         "laptopcomputer", "iphone.slash", "sun.max.fill", "heart.fill", "bicycle", "figure.mind.and.body",
                         "cup.and.saucer.fill", "globe", "paintbrush.fill", "checkmark.seal.fill"]
    static let goals = ["target", "flag.checkered", "star.fill", "trophy.fill", "airplane", "house.fill", "graduationcap.fill",
                        "banknote.fill", "book.closed.fill", "figure.run", "heart.fill", "briefcase.fill", "car.fill",
                        "camera.fill", "guitars.fill", "mountain.2.fill", "laptopcomputer", "globe.europe.africa.fill"]
    static let categories = ["cart.fill", "fork.knife", "house.fill", "car.fill", "tram.fill", "bolt.fill", "wifi",
                             "tv.fill", "gamecontroller.fill", "tshirt.fill", "cross.case.fill", "gift.fill", "airplane",
                             "book.fill", "pawprint.fill", "figure.2.and.child.holdinghands", "creditcard.fill",
                             "banknote.fill", "briefcase.fill", "chart.line.uptrend.xyaxis", "ellipsis.circle.fill"]
}

struct EmptyPanelText: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}
