import SwiftData
import SwiftUI

struct GoalsView: View {
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @State private var editing: Goal?
    @State private var creating = false

    private var active: [Goal] { goals.filter { !$0.isCompleted } }
    private var completed: [Goal] { goals.filter(\.isCompleted) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if goals.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun objectif", systemImage: "flag.checkered")
                    } description: {
                        Text("Fixez-vous un cap : épargner, lire, voyager, courir… avec des étapes ou un chiffre à atteindre.")
                    } actions: {
                        Button("Créer un objectif") { creating = true }.buttonStyle(.borderedProminent)
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], spacing: 18) {
                        ForEach(active) { goal in
                            GoalCard(goal: goal) { editing = goal }
                        }
                    }
                    if !completed.isEmpty {
                        Text("Objectifs atteints").font(.title2.bold()).padding(.top, 8)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18, alignment: .top)], spacing: 18) {
                            ForEach(completed) { goal in
                                GoalCard(goal: goal) { editing = goal }
                                    .opacity(0.75)
                            }
                        }
                    }
                }
            }
            .padding(26)
        }
        .navigationTitle("Objectifs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Label("Nouvel objectif", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $creating) { GoalEditor(goal: nil) }
        .sheet(item: $editing) { goal in GoalEditor(goal: goal) }
    }
}

struct GoalCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var goal: Goal
    var onEdit: () -> Void
    @State private var newMilestone = ""

    var body: some View {
        Panel {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    ProgressRing(progress: goal.progress, color: goal.color, lineWidth: 8)
                    Image(systemName: goal.isCompleted ? "checkmark" : goal.icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(goal.color)
                }
                .frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text(goal.title).font(.headline)
                    Text(goal.progressText).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    if let deadline = goal.deadlineText {
                        Label(deadline, systemImage: "calendar")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(deadline.hasPrefix("En retard") ? Color.red : Color.secondary)
                    }
                }
                Spacer()
                Button(action: onEdit) {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            if !goal.note.isEmpty {
                Text(goal.note).font(.subheadline).foregroundStyle(.secondary)
            }

            if goal.usesMilestones {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(goal.sortedMilestones) { milestone in
                        Button {
                            milestone.isDone.toggle()
                            goal.refreshCompletion()
                            try? context.save()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: milestone.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(milestone.isDone ? goal.color : Color.secondary)
                                Text(milestone.title)
                                    .strikethrough(milestone.isDone, color: .secondary)
                                    .foregroundStyle(milestone.isDone ? Color.secondary : Color.primary)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        TextField("Ajouter une étape", text: $newMilestone)
                            .onSubmit(addMilestone)
                        Button("Ajouter", action: addMilestone)
                            .disabled(newMilestone.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .font(.subheadline)
                }
            } else {
                ProgressView(value: goal.progress).tint(goal.color)
                HStack(spacing: 8) {
                    ForEach(quickSteps, id: \.self) { step in
                        Button("+\(format(step))") {
                            goal.current = min(goal.target, goal.current + step)
                            goal.refreshCompletion()
                            try? context.save()
                        }
                        .buttonStyle(.bordered)
                        .tint(goal.color)
                    }
                    Spacer()
                    Button {
                        goal.current = max(0, goal.current - (quickSteps.first ?? 1))
                        goal.refreshCompletion()
                        try? context.save()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.subheadline)
            }
        }
    }

    private var quickSteps: [Double] {
        let target = max(goal.target, 1)
        if target <= 20 { return [1] }
        if target <= 200 { return [1, 5, 10] }
        if target <= 2000 { return [10, 50, 100] }
        return [50, 100, 500]
    }

    private func format(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func addMilestone() {
        let title = newMilestone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let milestone = Milestone(title: title, order: (goal.milestones.map(\.order).max() ?? -1) + 1)
        context.insert(milestone)
        milestone.goal = goal
        goal.refreshCompletion()
        try? context.save()
        newMilestone = ""
    }
}

struct GoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let goal: Goal?

    @State private var title = ""
    @State private var note = ""
    @State private var icon = "target"
    @State private var colorIndex = 0
    @State private var hasDeadline = true
    @State private var deadline = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now
    @State private var usesMilestones = true
    @State private var target: Double = 10
    @State private var current: Double = 0
    @State private var unit = ""
    @State private var milestonesText = ""
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Objectif") {
                    TextField("Titre (ex. : Courir un semi-marathon)", text: $title)
                    TextField("Pourquoi ? (facultatif)", text: $note, axis: .vertical)
                }
                Section("Suivi") {
                    Picker("Mesure", selection: $usesMilestones) {
                        Text("Étapes").tag(true)
                        Text("Chiffre à atteindre").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if usesMilestones {
                        if goal == nil {
                            TextField("Une étape par ligne", text: $milestonesText, axis: .vertical)
                                .lineLimit(3...8)
                        } else {
                            Text("Ajoutez ou cochez les étapes directement sur la carte de l'objectif.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } else {
                        LabeledContent("Cible") {
                            TextField("Cible", value: $target, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                        LabeledContent("Actuel") {
                            TextField("Actuel", value: $current, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                        TextField("Unité (€, km, livres…)", text: $unit)
                    }
                }
                Section("Échéance") {
                    Toggle("Date limite", isOn: $hasDeadline)
                    if hasDeadline {
                        DatePicker("Date", selection: $deadline, displayedComponents: .date)
                    }
                }
                Section("Couleur") { ColorPickerRow(selection: $colorIndex) }
                Section("Icône") {
                    SymbolPicker(selection: $icon, color: Palette.color(colorIndex), symbols: SymbolSets.goals)
                }
                if goal != nil {
                    Section {
                        Button("Supprimer l'objectif", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(goal == nil ? "Nouvel objectif" : "Modifier l'objectif")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || (!usesMilestones && target <= 0))
                }
            }
            .confirmationDialog("Supprimer cet objectif ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let goal { context.delete(goal) }
                    try? context.save()
                    dismiss()
                }
            }
            .onAppear {
                guard let goal else { return }
                title = goal.title
                note = goal.note
                icon = goal.icon
                colorIndex = goal.colorIndex
                hasDeadline = goal.deadline != nil
                deadline = goal.deadline ?? deadline
                usesMilestones = goal.usesMilestones
                target = goal.target
                current = goal.current
                unit = goal.unit
            }
        }
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let model: Goal
        if let goal {
            model = goal
        } else {
            model = Goal(title: trimmed, icon: icon, colorIndex: colorIndex, usesMilestones: usesMilestones)
            context.insert(model)
            if usesMilestones {
                let lines = milestonesText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                for (order, line) in lines.enumerated() {
                    let milestone = Milestone(title: line, order: order)
                    context.insert(milestone)
                    milestone.goal = model
                }
            }
        }
        model.title = trimmed
        model.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        model.icon = icon
        model.colorIndex = colorIndex
        model.deadline = hasDeadline ? deadline : nil
        model.usesMilestones = usesMilestones
        model.target = max(target, 0.0001)
        model.current = current
        model.unit = unit.trimmingCharacters(in: .whitespaces)
        model.refreshCompletion()
        try? context.save()
        dismiss()
    }
}
