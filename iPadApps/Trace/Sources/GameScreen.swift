import SwiftUI

/// One sheet: the toolbar, the board, the hint, and the result.
struct GameScreen: View {
    @StateObject private var game: TraceGame
    @ObservedObject var progress: TraceProgress
    @Binding var playing: Int?

    init(index: Int, audio: TraceAudio, progress: TraceProgress, playing: Binding<Int?>) {
        _game = StateObject(wrappedValue: TraceGame(index: index, audio: audio, progress: progress))
        self.progress = progress
        _playing = playing
    }

    var body: some View {
        VStack(spacing: 0) {
            GameToolbar(game: game) { playing = nil }
            TraceBoard(game: game)
                .overlay(alignment: .bottomLeading) {
                    if game.showHint && game.phase == .drawing {
                        HintCard(text: game.level.hint) { game.showHint = false }
                            .padding(28)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .overlay(alignment: .top) {
                    if case .failed(let reason) = game.phase {
                        Text(reason)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color(red: 0.75, green: 0.15, blue: 0.2), in: Capsule())
                            .padding(.top, 20)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
        }
        .overlay {
            if case .won(let stars) = game.phase {
                WinCard(game: game, stars: stars, hasNext: game.index + 1 < Levels.all.count,
                        next: { playing = game.index + 1 },
                        retry: { game.reset() },
                        menu: { playing = nil })
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: game.phase)
        .animation(.easeOut(duration: 0.25), value: game.showHint)
        .onAppear {
            game.startTicking()
            if let strokes = ShotMode.strokes {
                for stroke in strokes { game.loadStroke(stroke) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { game.release() }
                if !ShotMode.waitsForWin { ShotMode.markReady(after: 1.7) }
            } else if ShotMode.isActive {
                ShotMode.markReady(after: 1.2)
            }
        }
        .onChange(of: game.phase) { _, phase in
            if ShotMode.waitsForWin, case .won = phase { ShotMode.markReady(after: 1.0) }
        }
        .onDisappear { game.stopTicking() }
    }
}

struct GameToolbar: View {
    @ObservedObject var game: TraceGame
    var back: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button("Sommaire", systemImage: "chevron.left", action: back)
                .font(.headline)
            VStack(alignment: .leading, spacing: 0) {
                Text("Feuille \(game.index + 1)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(game.level.title)
                    .font(.system(.title3, design: .serif).italic())
            }
            Spacer()
            InkGauge(used: game.inkUsed, total: game.level.ink, par: game.level.par)
                .frame(width: 260)
            Spacer()
            Group {
                Button("Indice", systemImage: "lightbulb") { game.showHint.toggle() }
                Button("Annuler le dernier trait", systemImage: "arrow.uturn.backward") { game.undo() }
                    .disabled(game.strokeCount == 0 || game.phase != .drawing)
                Button("Tout effacer", systemImage: "trash") { game.clearAll() }
                    .disabled(game.strokeCount == 0 || game.phase != .drawing)
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 44, height: 44)
            Button(action: { game.isRunning ? game.reset() : game.release() }) {
                Label(game.isRunning ? "Reprendre le crayon" : "Lâcher la bille",
                      systemImage: game.isRunning ? "pencil" : "play.fill")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(game.isRunning ? Color.white.opacity(0.15) : Color(red: 0.95, green: 0.55, blue: 0.2),
                                in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isResultShowing)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(height: 66)
    }

    private var isResultShowing: Bool {
        if case .won = game.phase { return true }
        return false
    }
}

/// Remaining ink, with the marks for three and two stars.
struct InkGauge: View {
    var used: Double
    var total: Double
    var par: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Encre")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("\(Int(max(0, total - used).rounded())) restants")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
            Canvas { ctx, size in
                let h: CGFloat = 10
                let top: CGFloat = 3
                let bar = Path(roundedRect: CGRect(x: 0, y: top, width: size.width, height: h), cornerRadius: h / 2)
                ctx.fill(bar, with: .color(.white.opacity(0.12)))
                let left = max(0, 1 - used / max(total, 1))
                let fill = Path(roundedRect: CGRect(x: 0, y: top, width: size.width * left, height: h), cornerRadius: h / 2)
                ctx.fill(fill, with: .color(Color(red: 0.35, green: 0.55, blue: 1)))
                for (mark, stars) in [(par, 3), (par * 1.5, 2)] where mark < total {
                    let x = size.width * (1 - mark / total)
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 0))
                    tick.addLine(to: CGPoint(x: x, y: top + h + 3))
                    ctx.stroke(tick, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                    ctx.draw(Text(String(repeating: "★", count: stars)).font(.system(size: 8)).foregroundStyle(.yellow),
                             at: CGPoint(x: x, y: top + h + 9))
                }
            }
            .frame(height: 26)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Encre restante")
        .accessibilityValue("\(Int(max(0, total - used).rounded())) sur \(Int(total))")
    }
}

struct HintCard: View {
    var text: String
    var dismiss: () -> Void

    var body: some View {
        Button(action: dismiss) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb.fill")
                    .foregroundStyle(Color(red: 0.95, green: 0.6, blue: 0.1))
                Text(text.frenchSpacing)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(Color(red: 0.2, green: 0.2, blue: 0.25))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: 380, alignment: .leading)
            .background(Color(red: 1, green: 0.96, blue: 0.7), in: RoundedRectangle(cornerRadius: 4))
            .rotationEffect(.degrees(-1.5))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Touchez pour masquer l'indice.")
    }
}

struct WinCard: View {
    @ObservedObject var game: TraceGame
    var stars: Int
    var hasNext: Bool
    var next: () -> Void
    var retry: () -> Void
    var menu: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Réussi")
                    .font(.system(size: 48, weight: .regular, design: .serif).italic())
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { k in
                        Image(systemName: k < stars ? "star.fill" : "star")
                            .font(.system(size: 36))
                            .foregroundStyle(k < stars ? Color(red: 0.95, green: 0.7, blue: 0.1) : Color.gray.opacity(0.5))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(stars) étoiles sur 3")
                Text(summary.frenchSpacing)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Rejouer", systemImage: "arrow.counterclockwise", action: retry)
                        .buttonStyle(.bordered)
                    Button("Sommaire", systemImage: "square.grid.3x3", action: menu)
                        .buttonStyle(.bordered)
                    if hasNext {
                        Button("Feuille suivante", systemImage: "arrow.right", action: next)
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.95, green: 0.55, blue: 0.2))
                    }
                }
                .font(.headline)
                .controlSize(.large)
            }
            .padding(36)
            .background(Color(red: 0.985, green: 0.975, blue: 0.95), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(Color(red: 0.15, green: 0.15, blue: 0.2))
            .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
            .environment(\.colorScheme, .light)
        }
    }

    private var summary: String {
        let used = Int(game.inkUsed.rounded())
        let par = Int(game.level.par)
        if stars == 3 { return "\(used) unités d'encre. Trois étoiles : \(par) ou moins." }
        return "\(used) unités d'encre. Pour trois étoiles : \(par) ou moins."
    }
}
