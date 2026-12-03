import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    @Query private var cards: [Card]
    @Query(sort: \ReviewLog.date) private var logs: [ReviewLog]

    private struct DayCount: Identifiable {
        let day: Date
        let count: Int
        var id: Date { day }
    }

    private struct StateCount: Identifiable {
        let state: CardState
        let count: Int
        var id: String { state.rawValue }
    }

    private struct ForecastCount: Identifiable {
        let day: Date
        let count: Int
        var id: Date { day }
    }

    private var last30Days: [DayCount] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var counts: [Date: Int] = [:]
        for log in logs {
            counts[calendar.startOfDay(for: log.date), default: 0] += 1
        }
        return (0..<30).reversed().compactMap { offset -> DayCount? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DayCount(day: day, count: counts[day] ?? 0)
        }
    }

    private var forecast: [ForecastCount] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var counts: [Date: Int] = [:]
        for card in cards where !card.isNew {
            let day = max(calendar.startOfDay(for: card.due), today)
            counts[day, default: 0] += 1
        }
        return (0..<14).compactMap { offset -> ForecastCount? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return ForecastCount(day: day, count: counts[day] ?? 0)
        }
    }

    private var states: [StateCount] {
        CardState.allCases.map { state in StateCount(state: state, count: cards.filter { $0.state == state }.count) }
    }

    private var retention: Int? {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        let recent = logs.filter { $0.date >= since }
        guard !recent.isEmpty else { return nil }
        let remembered = recent.filter { $0.grade != Grade.again.rawValue }.count
        return Int((Double(remembered) / Double(recent.count) * 100).rounded())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
                    StatTile(title: "Révisions au total", value: "\(logs.count)", symbol: "checkmark.circle.fill", color: .green)
                    StatTile(title: "Jours d'affilée", value: "\(StudyStats.streak(logs: logs))", symbol: "flame.fill", color: .red)
                    StatTile(title: "Taux de réussite (30 j)", value: retention.map { "\($0) %" } ?? "—", symbol: "target", color: .blue)
                    StatTile(title: "Cartes", value: "\(cards.count)", symbol: "rectangle.stack.fill", color: .orange)
                }

                chartCard(title: "Révisions des 30 derniers jours") {
                    Chart(last30Days) { item in
                        BarMark(x: .value("Jour", item.day, unit: .day),
                                y: .value("Révisions", item.count))
                            .foregroundStyle(Color.orange.gradient)
                            .cornerRadius(4)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        }
                    }
                    .frame(height: 220)
                }

                HStack(alignment: .top, spacing: 18) {
                    chartCard(title: "État des cartes") {
                        Chart(states) { item in
                            SectorMark(angle: .value("Cartes", item.count),
                                       innerRadius: .ratio(0.6),
                                       angularInset: 2)
                                .foregroundStyle(item.state.color)
                                .cornerRadius(4)
                        }
                        .frame(height: 200)
                        HStack(spacing: 14) {
                            ForEach(states) { item in
                                Label("\(item.state.rawValue) : \(item.count)", systemImage: "circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(item.state.color)
                            }
                        }
                    }

                    chartCard(title: "À réviser dans les 14 prochains jours") {
                        Chart(forecast) { item in
                            BarMark(x: .value("Jour", item.day, unit: .day),
                                    y: .value("Cartes", item.count))
                                .foregroundStyle(Color.blue.gradient)
                                .cornerRadius(4)
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            }
                        }
                        .frame(height: 220)
                    }
                }
            }
            .padding(28)
        }
        .navigationTitle("Statistiques")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chartCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
