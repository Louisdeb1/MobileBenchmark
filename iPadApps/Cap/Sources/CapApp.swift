import LocalAuthentication
import SwiftData
import SwiftUI

@main
struct CapApp: App {
    var body: some Scene {
        WindowGroup {
            LockGate {
                RootView()
            }
        }
        .modelContainer(for: allModelTypes)
    }
}

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard, budget, habits, goals, journal, insights, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Tableau de bord"
        case .budget: return "Budget"
        case .habits: return "Habitudes"
        case .goals: return "Objectifs"
        case .journal: return "Journal"
        case .insights: return "Bilans IA"
        case .settings: return "Réglages"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .budget: return "creditcard.fill"
        case .habits: return "checkmark.circle.fill"
        case .goals: return "flag.checkered"
        case .journal: return "book.closed.fill"
        case .insights: return "sparkles"
        case .settings: return "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .dashboard: return .blue
        case .budget: return .green
        case .habits: return .orange
        case .goals: return .red
        case .journal: return .pink
        case .insights: return .purple
        case .settings: return .gray
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppSection? = .dashboard
    @AppStorage("onboarded") private var onboarded = false
    @State private var showOnboarding = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(AppSection.allCases) { section in
                    Label {
                        Text(section.title)
                    } icon: {
                        IconBadge(symbol: section.symbol, color: section.color, size: 28)
                    }
                    .tag(section)
                }
            }
            .navigationTitle("Cap")
        } detail: {
            NavigationStack {
                switch selection ?? .dashboard {
                case .dashboard: DashboardView(navigate: { selection = $0 })
                case .budget: BudgetView()
                case .habits: HabitsView()
                case .goals: GoalsView()
                case .journal: JournalView()
                case .insights: InsightsView()
                case .settings: SettingsView()
                }
            }
        }
        .onAppear {
            if !onboarded { showOnboarding = true }
            RecurringEngine.generateDue(context: context)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { RecurringEngine.generateDue(context: context) }
        }
        .onChange(of: onboarded) { _, value in
            if !value {
                selection = .dashboard
                showOnboarding = true
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView { withDemo in
                if withDemo { DemoData.load(into: context) } else { DemoData.loadDefaultCategories(into: context) }
                onboarded = true
                showOnboarding = false
            }
            .interactiveDismissDisabled()
        }
    }
}

struct OnboardingView: View {
    var onFinish: (Bool) -> Void
    @AppStorage("currency") private var currency = "EUR"

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 10)
            Image(systemName: "mountain.2.fill")
                .font(.system(size: 64))
                .foregroundStyle(.linearGradient(colors: [.teal, .indigo], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 10) {
                Text("Bienvenue dans Cap").font(.largeTitle.bold())
                Text("Votre budget, vos habitudes, vos objectifs et votre humeur au même endroit, avec un bilan hebdomadaire rédigé par Apple Intelligence. Tout reste sur votre iPad.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 520)
            }
            HStack(spacing: 18) {
                feature("creditcard.fill", "Budget", .green)
                feature("checkmark.circle.fill", "Habitudes", .orange)
                feature("flag.checkered", "Objectifs", .red)
                feature("face.smiling", "Humeur", .pink)
                feature("sparkles", "Bilans IA", .purple)
            }
            Picker("Devise", selection: $currency) {
                Text("Euro (€)").tag("EUR")
                Text("Franc suisse (CHF)").tag("CHF")
                Text("Dollar canadien ($)").tag("CAD")
                Text("Dollar US ($)").tag("USD")
                Text("Livre (£)").tag("GBP")
            }
            .pickerStyle(.menu)
            VStack(spacing: 12) {
                Button {
                    onFinish(true)
                } label: {
                    Text("Découvrir avec des exemples").font(.headline).frame(maxWidth: 360)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button {
                    onFinish(false)
                } label: {
                    Text("Commencer avec une page blanche").frame(maxWidth: 360)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Text("Les exemples peuvent être effacés à tout moment dans Réglages.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 10)
        }
        .padding(40)
    }

    private func feature(_ symbol: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 8) {
            IconBadge(symbol: symbol, color: color, size: 52)
            Text(title).font(.caption.weight(.medium))
        }
    }
}

/// Optional Face ID lock (Réglages › Verrouiller avec Face ID).
struct LockGate<Content: View>: View {
    @AppStorage("faceIDLock") private var lockEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    // Already unlocked when the lock was off at launch: turning it on later in Settings must not lock the screen at once.
    @State private var unlocked = !UserDefaults.standard.bool(forKey: "faceIDLock")
    @State private var authenticating = false
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            content
            if lockEnabled && !unlocked {
                VStack(spacing: 18) {
                    Image(systemName: "lock.fill").font(.system(size: 54))
                    Text("Cap est verrouillé").font(.title2.bold())
                    Button("Déverrouiller") { authenticate() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.ultraThickMaterial)
                .transition(.opacity)
            }
        }
        .onAppear { if lockEnabled { authenticate() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, lockEnabled { unlocked = false }
            if phase == .active, lockEnabled, !unlocked { authenticate() }
        }
    }

    private func authenticate() {
        guard !authenticating, !unlocked else { return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            unlocked = true
            return
        }
        authenticating = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Déverrouiller Cap") { success, _ in
            DispatchQueue.main.async {
                authenticating = false
                withAnimation { unlocked = success }
            }
        }
    }
}
