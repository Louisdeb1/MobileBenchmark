import SwiftUI

@main
struct ShaderLabApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @State private var store = ShaderStore()
    @State private var session: ShaderSession? = ShaderSession()
    @State private var selection: ShaderDocument.ID?
    @State private var layout: EditorLayout = .split
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let session {
            NavigationSplitView(columnVisibility: $columnVisibility) {
                ShaderListView(store: store, selection: $selection)
            } detail: {
                if let id = selection, store.document(id) != nil {
                    EditorScreen(store: store, session: session, documentID: id, layout: $layout)
                        .id(id)
                } else {
                    ContentUnavailableView("Aucun shader ouvert",
                                           systemImage: "square.and.pencil",
                                           description: Text("Choisissez un shader dans la liste ou créez-en un avec +."))
                }
            }
            .onChange(of: selection, initial: true) { _, newValue in
                if let document = store.document(newValue) {
                    session.open(document.source)
                }
            }
            .onChange(of: layout) { _, newValue in
                withAnimation {
                    columnVisibility = newValue == .preview ? .detailOnly : .automatic
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { store.saveNow() }
            }
            .onAppear {
                if selection == nil { selection = store.sortedDocuments.first?.id }
            }
        } else {
            ContentUnavailableView("Metal n'est pas disponible",
                                   systemImage: "exclamationmark.triangle",
                                   description: Text("Cet appareil ne permet pas de compiler des shaders."))
        }
    }
}

struct ShaderListView: View {
    let store: ShaderStore
    @Binding var selection: ShaderDocument.ID?

    var body: some View {
        List(selection: $selection) {
            Section("Mes shaders") {
                ForEach(store.sortedDocuments) { document in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(document.name)
                            .font(.body.weight(.medium))
                        Text(document.modified.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(document.id)
                    .contextMenu {
                        Button {
                            selection = store.duplicate(document.id)
                        } label: {
                            Label("Dupliquer", systemImage: "plus.square.on.square")
                        }
                        Button(role: .destructive) {
                            delete(document.id)
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            delete(document.id)
                        } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    }
                }
            }

            Section("Exemples") {
                ForEach(ShaderTemplate.presets) { preset in
                    Button {
                        selection = store.create(from: preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Label(preset.name, systemImage: "sparkles")
                                .font(.body.weight(.medium))
                            if !preset.summary.isEmpty {
                                Text(preset.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Shader Lab")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    selection = store.create()
                } label: {
                    Label("Nouveau shader", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }

    private func delete(_ id: ShaderDocument.ID) {
        if selection == id { selection = nil }
        store.delete(id)
    }
}

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    private let inputs: [(String, String)] = [
        ("uv", "Position du pixel, de 0 à 1 (origine en bas à gauche)."),
        ("p", "Position centrée : l'axe le plus court va de -1 à 1."),
        ("u.time", "Temps écoulé en secondes."),
        ("u.frame", "Numéro de l'image."),
        ("u.resolution", "Taille de l'aperçu en pixels."),
        ("u.touch", "Dernière position du doigt ou du Pencil, de 0 à 1."),
        ("u.touchDown", "1 pendant que vous touchez l'aperçu, sinon 0."),
        ("u.pressure", "Pression de l'Apple Pencil, de 0 à 1."),
    ]

    private let helpers: [(String, String)] = [
        ("hash21(float2)", "Nombre pseudo-aléatoire entre 0 et 1."),
        ("noise(float2)", "Bruit de valeur lissé."),
        ("fbm(float2)", "Bruit fractal (6 octaves) : nuages, terrains…"),
        ("palette(t, a, b, c, d)", "Palette cosinus : a + b·cos(2π(c·t + d))."),
        ("rot(angle)", "Matrice 2×2 de rotation : rot(a) * p."),
        ("PI, TAU", "π et 2π."),
    ]

    private let shortcuts: [(String, String)] = [
        ("⌘R", "Compiler"),
        ("⌘N", "Nouveau shader"),
        ("⌘+ / ⌘-", "Taille du texte"),
        ("Tab", "Indenter de 4 espaces"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Écrivez la fonction **shade**, qui renvoie la couleur de chaque pixel. Elle est exécutée par le GPU pour chaque pixel, 120 fois par seconde.")
                    Text("float4 shade(float2 uv, float2 p, constant Uniforms &u) {\n    return float4(uv, 0.5, 1.0);\n}")
                        .font(.callout.monospaced())
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(EditorTheme.background), in: RoundedRectangle(cornerRadius: 10))
                }
                section("Entrées", rows: inputs)
                section("Fonctions fournies", rows: helpers)
                section("Raccourcis clavier", rows: shortcuts)
                Section("Astuces") {
                    Text("Le langage est le Metal Shading Language (proche du C++). Les fonctions sin, cos, mix, smoothstep, length, dot, normalize… sont disponibles.")
                    Text("Vous pouvez écrire vos propres fonctions au-dessus de shade.")
                    Text("Touchez une erreur dans la barre du bas pour aller à la ligne concernée.")
                }
            }
            .navigationTitle("Aide-mémoire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }

    private func section(_ title: String, rows: [(String, String)]) -> some View {
        Section(title) {
            ForEach(rows, id: \.0) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.0).font(.callout.monospaced().weight(.semibold))
                    Text(row.1).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}
