import Charts
import SwiftData
import SwiftUI

struct BudgetView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \MoneyTransaction.date, order: .reverse) private var transactions: [MoneyTransaction]
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @Query(sort: \RecurringRule.dayOfMonth) private var rules: [RecurringRule]

    @State private var month = Calendar.current.startOfMonth(for: .now)
    @State private var editing: MoneyTransaction?
    @State private var addingIncome: Bool?
    @State private var showCategories = false
    @State private var showRecurring = false
    @State private var filterCategory: String?

    private var monthTransactions: [MoneyTransaction] { BudgetMath.transactions(transactions, inMonthOf: month) }
    private var expenseCategories: [BudgetCategory] { categories.filter { !$0.isIncome } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                monthPicker
                summary
                HStack(alignment: .top, spacing: 18) {
                    categoryChart
                    paceChart
                }
                categoryBudgets
                transactionList
            }
            .padding(26)
        }
        .navigationTitle("Budget")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button { showCategories = true } label: { Label("Catégories et budgets", systemImage: "list.bullet.rectangle") }
                    Button { showRecurring = true } label: { Label("Opérations récurrentes", systemImage: "repeat") }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                Button { addingIncome = true } label: { Label("Revenu", systemImage: "plus.circle") }
                Button { addingIncome = false } label: { Label("Dépense", systemImage: "minus.circle.fill") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(item: $editing) { transaction in
            TransactionEditor(transaction: transaction, startAsIncome: transaction.isIncome)
        }
        .sheet(isPresented: Binding(get: { addingIncome != nil }, set: { if !$0 { addingIncome = nil } })) {
            TransactionEditor(transaction: nil, startAsIncome: addingIncome ?? false)
        }
        .sheet(isPresented: $showCategories) { CategoriesEditor() }
        .sheet(isPresented: $showRecurring) { RecurringEditor() }
    }

    // MARK: Header

    private var monthPicker: some View {
        HStack {
            Button {
                month = Calendar.current.date(byAdding: .month, value: -1, to: month) ?? month
            } label: {
                Image(systemName: "chevron.left.circle.fill").font(.title)
            }
            Text(month.formatted(.dateTime.month(.wide).year()).capitalized)
                .font(.title.bold())
                .frame(minWidth: 240)
            Button {
                month = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
            } label: {
                Image(systemName: "chevron.right.circle.fill").font(.title)
            }
            .disabled(month >= Calendar.current.startOfMonth(for: .now))
            Spacer()
        }
        .symbolRenderingMode(.hierarchical)
        .buttonStyle(.plain)
    }

    private var summary: some View {
        let spent = BudgetMath.spent(monthTransactions)
        let earned = BudgetMath.earned(monthTransactions)
        let balance = earned - spent
        let budget = BudgetMath.totalBudget(categories)
        let savingsRate = earned > 0 ? balance / earned : 0
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
            MetricTile(title: "Revenus", value: Money.format(earned, decimals: false), symbol: "arrow.down.circle.fill", color: .green)
            MetricTile(title: "Dépenses", value: Money.format(spent, decimals: false), symbol: "arrow.up.circle.fill", color: .red,
                       detail: budget > 0 ? "Budget : \(Money.format(budget, decimals: false))" : nil)
            MetricTile(title: "Solde du mois", value: Money.format(balance, decimals: false), symbol: "equal.circle.fill",
                       color: balance >= 0 ? .blue : .orange)
            MetricTile(title: "Taux d'épargne", value: earned > 0 ? "\(Int((savingsRate * 100).rounded())) %" : "—",
                       symbol: "leaf.circle.fill", color: .mint)
        }
    }

    // MARK: Charts

    private struct CategoryTotal: Identifiable {
        let name: String
        let total: Double
        let color: Color
        var id: String { name }
    }

    private var categoryTotals: [CategoryTotal] {
        var totals: [String: Double] = [:]
        for transaction in monthTransactions where !transaction.isIncome {
            totals[transaction.category?.name ?? "Sans catégorie", default: 0] += transaction.amount
        }
        return totals.map { name, total in
            CategoryTotal(name: name, total: total,
                          color: categories.first { $0.name == name }.map { Palette.color($0.colorIndex) } ?? .gray)
        }
        .sorted { $0.total > $1.total }
    }

    private var categoryChart: some View {
        Panel(title: "Répartition des dépenses", symbol: "chart.pie.fill", tint: .orange) {
            if categoryTotals.isEmpty {
                EmptyPanelText(text: "Aucune dépense ce mois-ci.")
            } else {
                Chart(categoryTotals) { item in
                    SectorMark(angle: .value("Montant", item.total), innerRadius: .ratio(0.55), angularInset: 1.5)
                        .foregroundStyle(item.color)
                        .cornerRadius(4)
                        .opacity(filterCategory == nil || filterCategory == item.name ? 1 : 0.3)
                }
                .frame(height: 200)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(categoryTotals.prefix(6)) { item in
                        Button {
                            filterCategory = filterCategory == item.name ? nil : item.name
                        } label: {
                            HStack {
                                Circle().fill(item.color).frame(width: 10, height: 10)
                                Text(item.name).font(.subheadline)
                                Spacer()
                                Text(Money.format(item.total, decimals: false)).font(.subheadline.monospacedDigit())
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private struct PacePoint: Identifiable {
        let day: Int
        let value: Double
        let series: String
        var id: String { "\(series)-\(day)" }
    }

    private var pacePoints: [PacePoint] {
        let calendar = Calendar.current
        let daysInMonth = calendar.daysInMonth(for: month)
        let isCurrentMonth = calendar.isDate(month, equalTo: .now, toGranularity: .month)
        let lastDay = isCurrentMonth ? calendar.component(.day, from: .now) : daysInMonth
        var perDay = Array(repeating: 0.0, count: daysInMonth + 1)
        for transaction in monthTransactions where !transaction.isIncome {
            let day = calendar.component(.day, from: transaction.date)
            if day <= daysInMonth { perDay[day] += transaction.amount }
        }
        var points: [PacePoint] = []
        var running = 0.0
        for day in 1...max(1, lastDay) {
            running += perDay[day]
            points.append(PacePoint(day: day, value: running, series: "Dépensé"))
        }
        let budget = BudgetMath.totalBudget(categories)
        if budget > 0 {
            points.append(PacePoint(day: 1, value: budget / Double(daysInMonth), series: "Rythme prévu"))
            points.append(PacePoint(day: daysInMonth, value: budget, series: "Rythme prévu"))
        }
        return points
    }

    private var paceChart: some View {
        Panel(title: "Rythme des dépenses", symbol: "chart.line.uptrend.xyaxis", tint: .blue) {
            Chart(pacePoints) { point in
                LineMark(x: .value("Jour", point.day), y: .value("Cumul", point.value))
                    .foregroundStyle(by: .value("Série", point.series))
                    .lineStyle(point.series == "Rythme prévu" ? StrokeStyle(lineWidth: 2, dash: [6, 4]) : StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
            }
            .chartForegroundStyleScale(["Dépensé": Color.blue, "Rythme prévu": Color.gray])
            .chartXAxisLabel("Jour du mois")
            .frame(height: 240)
            Text("Si la courbe bleue passe au-dessus de la ligne pointillée, vous dépensez plus vite que prévu.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Budgets per category

    private var categoryBudgets: some View {
        Panel(title: "Budgets par catégorie", symbol: "list.bullet.rectangle", tint: .green) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 14) {
                ForEach(expenseCategories) { category in
                    let spent = monthTransactions.filter { $0.category?.persistentModelID == category.persistentModelID && !$0.isIncome }
                        .reduce(0) { $0 + $1.amount }
                    let ratio = category.monthlyBudget > 0 ? spent / category.monthlyBudget : 0
                    HStack(spacing: 12) {
                        IconBadge(symbol: category.icon, color: Palette.color(category.colorIndex), size: 34)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(category.name).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(category.monthlyBudget > 0
                                     ? "\(Money.format(spent, decimals: false)) / \(Money.format(category.monthlyBudget, decimals: false))"
                                     : Money.format(spent, decimals: false))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(ratio > 1 ? Color.red : Color.secondary)
                            }
                            if category.monthlyBudget > 0 {
                                ProgressView(value: min(ratio, 1))
                                    .tint(ratio > 1 ? .red : (ratio > 0.85 ? .orange : Palette.color(category.colorIndex)))
                            }
                        }
                    }
                }
            }
            Button("Modifier les budgets") { showCategories = true }.font(.subheadline)
        }
    }

    // MARK: Transactions

    private var transactionList: some View {
        let filtered = monthTransactions.filter { filterCategory == nil || ($0.category?.name ?? "Sans catégorie") == filterCategory }
        let grouped = Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
        let days = grouped.keys.sorted(by: >)
        return Panel(title: filterCategory.map { "Opérations · \($0)" } ?? "Opérations", symbol: "list.bullet", tint: .secondary) {
            if filterCategory != nil {
                Button("Afficher toutes les catégories") { filterCategory = nil }.font(.subheadline)
            }
            if days.isEmpty {
                EmptyPanelText(text: "Aucune opération pour cette période.")
            }
            ForEach(days, id: \.self) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(day.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                    ForEach(grouped[day] ?? []) { transaction in
                        Button {
                            editing = transaction
                        } label: {
                            TransactionRow(transaction: transaction)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                context.delete(transaction)
                                try? context.save()
                            } label: {
                                Label("Supprimer", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }
}

struct TransactionRow: View {
    let transaction: MoneyTransaction

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: transaction.category?.icon ?? "questionmark",
                      color: transaction.category.map { Palette.color($0.colorIndex) } ?? .gray, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.note.isEmpty ? (transaction.category?.name ?? "Opération") : transaction.note)
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 4) {
                    Text(transaction.category?.name ?? "Sans catégorie")
                    if transaction.recurringID != nil {
                        Image(systemName: "repeat")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Text((transaction.isIncome ? "+" : "−") + Money.format(transaction.amount))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(transaction.isIncome ? Color.green : Color.primary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Editors

struct TransactionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    let transaction: MoneyTransaction?
    let startAsIncome: Bool

    @State private var isIncome = false
    @State private var amountText = ""
    @State private var note = ""
    @State private var date = Date.now
    @State private var categoryID: PersistentIdentifier?
    @FocusState private var amountFocused: Bool

    private var amount: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: ""))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $isIncome) {
                    Text("Dépense").tag(false)
                    Text("Revenu").tag(true)
                }
                .pickerStyle(.segmented)

                Section("Montant") {
                    HStack {
                        TextField("0,00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .focused($amountFocused)
                        Text(Money.currencyCode).foregroundStyle(.secondary)
                    }
                }

                Section("Catégorie") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                        ForEach(categories.filter { $0.isIncome == isIncome }) { category in
                            Button {
                                categoryID = category.persistentModelID
                            } label: {
                                VStack(spacing: 6) {
                                    IconBadge(symbol: category.icon, color: Palette.color(category.colorIndex), size: 36)
                                    Text(category.name).font(.caption).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(categoryID == category.persistentModelID ? Palette.color(category.colorIndex).opacity(0.2) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Détails") {
                    TextField("Note (ex. : Supermarché)", text: $note)
                    DatePicker("Date", selection: $date, displayedComponents: [.date, .hourAndMinute])
                }

                if transaction != nil {
                    Section {
                        Button("Supprimer l'opération", role: .destructive) {
                            if let transaction { context.delete(transaction) }
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(transaction == nil ? (isIncome ? "Nouveau revenu" : "Nouvelle dépense") : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled((amount ?? 0) <= 0)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        if let transaction {
            isIncome = transaction.isIncome
            amountText = String(format: "%.2f", transaction.amount).replacingOccurrences(of: ".", with: ",")
            note = transaction.note
            date = transaction.date
            categoryID = transaction.category?.persistentModelID
        } else {
            isIncome = startAsIncome
            categoryID = categories.first { $0.isIncome == startAsIncome }?.persistentModelID
            amountFocused = true
        }
    }

    private func save() {
        guard let amount, amount > 0 else { return }
        let target: MoneyTransaction
        if let transaction {
            target = transaction
            target.amount = amount
            target.isIncome = isIncome
        } else {
            target = MoneyTransaction(amount: amount, isIncome: isIncome, date: date)
            context.insert(target)
        }
        target.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        target.date = date
        let chosen = categories.first { $0.persistentModelID == categoryID && $0.isIncome == isIncome }
        target.category = chosen ?? categories.first { $0.isIncome == isIncome }
        try? context.save()
        dismiss()
    }
}

struct CategoriesEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]
    @State private var editing: BudgetCategory?

    var body: some View {
        NavigationStack {
            List {
                Section("Dépenses") {
                    ForEach(categories.filter { !$0.isIncome }) { category in row(category) }
                }
                Section("Revenus") {
                    ForEach(categories.filter(\.isIncome)) { category in row(category) }
                }
                Section {
                    Button {
                        let category = BudgetCategory(name: "Nouvelle catégorie", icon: "tag.fill",
                                                      colorIndex: categories.count, sortOrder: categories.count)
                        context.insert(category)
                        try? context.save()
                        editing = category
                    } label: {
                        Label("Ajouter une catégorie", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("Catégories et budgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .sheet(item: $editing) { category in
                CategoryForm(category: category)
            }
        }
    }

    private func row(_ category: BudgetCategory) -> some View {
        Button {
            editing = category
        } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: category.icon, color: Palette.color(category.colorIndex), size: 30)
                Text(category.name)
                Spacer()
                if !category.isIncome {
                    Text(category.monthlyBudget > 0 ? Money.format(category.monthlyBudget, decimals: false) + " / mois" : "Pas de budget")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .swipeActions {
            Button(role: .destructive) {
                context.delete(category)
                try? context.save()
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
    }
}

struct CategoryForm: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var category: BudgetCategory

    var body: some View {
        NavigationStack {
            Form {
                Section("Nom") {
                    TextField("Nom", text: $category.name)
                    Toggle("Catégorie de revenus", isOn: $category.isIncome)
                }
                if !category.isIncome {
                    Section("Budget mensuel") {
                        TextField("Montant", value: $category.monthlyBudget, format: .number)
                            .keyboardType(.decimalPad)
                    }
                }
                Section("Couleur") { ColorPickerRow(selection: $category.colorIndex) }
                Section("Icône") {
                    SymbolPicker(selection: $category.icon, color: Palette.color(category.colorIndex), symbols: SymbolSets.categories)
                }
            }
            .navigationTitle(category.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
    }
}

struct RecurringEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringRule.dayOfMonth) private var rules: [RecurringRule]
    @Query(sort: \BudgetCategory.sortOrder) private var categories: [BudgetCategory]

    @State private var title = ""
    @State private var amountText = ""
    @State private var isIncome = false
    @State private var dayOfMonth = 1
    @State private var categoryName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(rules) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.title).font(.body.weight(.medium))
                                Text("Le \(rule.dayOfMonth) de chaque mois · \(rule.categoryName)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text((rule.isIncome ? "+" : "−") + Money.format(rule.amount))
                                .monospacedDigit()
                                .foregroundStyle(rule.isIncome ? Color.green : Color.primary)
                            Toggle("", isOn: Binding(get: { rule.isActive }, set: { rule.isActive = $0 }))
                                .labelsHidden()
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(rules[index]) }
                        try? context.save()
                    }
                } header: {
                    Text("Vos opérations récurrentes")
                } footer: {
                    Text("Elles sont ajoutées automatiquement chaque mois au jour indiqué (loyer, salaire, abonnements…).")
                }

                Section("Ajouter") {
                    TextField("Libellé (ex. : Loyer)", text: $title)
                    TextField("Montant", text: $amountText).keyboardType(.decimalPad)
                    Picker("Type", selection: $isIncome) {
                        Text("Dépense").tag(false)
                        Text("Revenu").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Stepper("Le \(dayOfMonth) du mois", value: $dayOfMonth, in: 1...31)
                    Picker("Catégorie", selection: $categoryName) {
                        ForEach(categories.filter { $0.isIncome == isIncome }) { category in
                            Text(category.name).tag(category.name)
                        }
                    }
                    Button("Ajouter") { add() }
                        .disabled(title.isEmpty || parsedAmount == nil)
                }
            }
            .navigationTitle("Opérations récurrentes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .onAppear { categoryName = categories.first { !$0.isIncome }?.name ?? "" }
            .onChange(of: isIncome) { _, income in
                categoryName = categories.first { $0.isIncome == income }?.name ?? ""
            }
        }
    }

    private var parsedAmount: Double? {
        guard let value = Double(amountText.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return value
    }

    private func add() {
        guard let amount = parsedAmount else { return }
        let rule = RecurringRule(title: title, amount: amount, isIncome: isIncome, dayOfMonth: dayOfMonth,
                                 categoryName: categoryName, startDate: Calendar.current.startOfDay(for: .now))
        context.insert(rule)
        try? context.save()
        RecurringEngine.generateDue(context: context)
        title = ""
        amountText = ""
    }
}
