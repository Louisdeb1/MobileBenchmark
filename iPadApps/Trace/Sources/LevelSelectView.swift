import SwiftUI

/// The notebook's table of contents: three chapters of ten sheets.
struct LevelSelectView: View {
    @ObservedObject var progress: TraceProgress
    var open: (Int) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                ForEach(Array(Levels.chapters.enumerated()), id: \.offset) { c, chapter in
                    ChapterRow(chapter: chapter, firstIndex: firstIndex(of: c), progress: progress, open: open)
                }
                Text("Les étoiles dépendent de l'encre : sous le premier repère de la jauge, trois étoiles ; sous le second, deux.".frenchSpacing)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 44)
            .padding(.top, 34)
        }
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tracé")
                    .font(.system(size: 76, weight: .regular, design: .serif).italic())
                Text("Une bille, un stylo bleu, trente feuilles à petits carreaux.")
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                Label("\(progress.total) / \(Levels.all.count * 3)", systemImage: "star.fill")
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Color(red: 0.98, green: 0.75, blue: 0.2))
                    .accessibilityLabel("\(progress.total) étoiles sur \(Levels.all.count * 3)")
                Toggle(isOn: $progress.sound) {
                    Label("Sons", systemImage: progress.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .toggleStyle(.button)
                .tint(.white.opacity(0.3))
            }
        }
    }

    private func firstIndex(of chapter: Int) -> Int {
        Levels.chapters.prefix(chapter).reduce(0) { $0 + $1.levels.count }
    }
}

struct ChapterRow: View {
    let chapter: Chapter
    let firstIndex: Int
    @ObservedObject var progress: TraceProgress
    var open: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(chapter.title)
                    .font(.system(.title2, design: .serif).weight(.semibold))
                Text(chapter.subtitle)
                    .font(.system(.callout, design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.6))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(Array(chapter.levels.enumerated()), id: \.offset) { k, level in
                    let index = firstIndex + k
                    SheetTile(number: index + 1, title: level.title, stars: progress.stars[index],
                              unlocked: progress.isUnlocked(index)) { open(index) }
                }
            }
        }
    }
}

struct SheetTile: View {
    var number: Int
    var title: String
    var stars: Int
    var unlocked: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(number)")
                        .font(.system(size: 30, weight: .regular, design: .serif))
                    Spacer()
                    if !unlocked {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                    }
                }
                Text(title)
                    .font(.system(.subheadline, design: .serif).italic())
                    .lineLimit(1)
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { k in
                        Image(systemName: k < stars ? "star.fill" : "star")
                            .font(.caption)
                            .foregroundStyle(k < stars ? Color(red: 0.92, green: 0.62, blue: 0.05) : emptyStar)
                    }
                }
            }
            .foregroundStyle(unlocked ? Color(red: 0.12, green: 0.2, blue: 0.55) : Color.white.opacity(0.5))
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(unlocked ? AnyShapeStyle(paper) : AnyShapeStyle(Color.white.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                if !unlocked {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.12))
                }
            }
            .shadow(color: .black.opacity(unlocked ? 0.3 : 0), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
        .accessibilityLabel(unlocked ? "Feuille \(number), \(title), \(stars) étoiles sur 3" : "Feuille \(number), verrouillée")
    }

    private var emptyStar: Color { unlocked ? Color.gray.opacity(0.45) : Color.white.opacity(0.2) }

    private var paper: some ShapeStyle {
        LinearGradient(colors: [Color(red: 0.99, green: 0.98, blue: 0.95), Color(red: 0.95, green: 0.93, blue: 0.88)],
                       startPoint: .top, endPoint: .bottom)
    }
}
