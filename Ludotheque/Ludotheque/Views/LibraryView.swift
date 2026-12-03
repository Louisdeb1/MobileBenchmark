import SwiftUI
import UIKit
import Combine

struct LibraryView: View {
    enum SortOrder: String, CaseIterable, Identifiable {
        case name = "Nom"
        case size = "Taille"
        case recent = "Ajout récent"

        var id: String { rawValue }
    }

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var local: LocalStore

    @State private var searchText = ""
    @State private var platformFilter: String?
    @State private var sortOrder: SortOrder = .name
    @State private var onlyOnDevice = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(library.serverInfo?.name ?? "Ludothèque")
                .searchable(text: $searchText, prompt: "Rechercher un jeu")
                .navigationDestination(for: Game.self) { game in
                    GameDetailView(game: game)
                }
                .toolbar { toolbarContent }
                .refreshable { await library.refresh(using: settings.client) }
                .onReceive(NotificationCenter.default.publisher(for: .ludothequeServerChanged)) { _ in
                    Task { await library.refresh(using: settings.client) }
                }
        }
    }

    private var filteredGames: [Game] {
        var list = library.games
        if let platformFilter {
            list = list.filter { $0.platform == platformFilter }
        }
        if onlyOnDevice {
            list = list.filter { local.contains($0) }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(query) || $0.file.localizedCaseInsensitiveContains(query)
            }
        }
        switch sortOrder {
        case .name:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .size:
            list.sort { $0.size > $1.size }
        case .recent:
            list.sort { ($0.modified ?? 0) > ($1.modified ?? 0) }
        }
        return list
    }

    @ViewBuilder
    private var content: some View {
        if !settings.isConfigured {
            ContentUnavailableView {
                Label("Aucun serveur configuré", systemImage: "server.rack")
            } description: {
                Text("Lance le serveur Ludothèque sur ta machine de stockage, puis saisis son adresse dans l'onglet Serveur.")
            }
        } else if library.games.isEmpty && library.isLoading {
            ProgressView("Chargement de la bibliothèque…")
        } else if library.games.isEmpty, let error = library.errorMessage {
            ContentUnavailableView {
                Label("Serveur injoignable", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Réessayer") {
                    Task { await library.refresh(using: settings.client) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if library.games.isEmpty {
            ContentUnavailableView {
                Label("Aucun jeu sur le serveur", systemImage: "gamecontroller")
            } description: {
                Text("Dépose tes IPA, ISO ou ROM dans le dossier partagé par le serveur, puis tire vers le bas pour actualiser.")
            }
        } else {
            let games = filteredGames
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    StorageOverview()
                    platformChips
                    if games.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .frame(maxWidth: .infinity)
                    } else {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 160, maximum: 230), spacing: 18)],
                            alignment: .leading,
                            spacing: 24
                        ) {
                            ForEach(games) { game in
                                NavigationLink(value: game) {
                                    GameCard(game: game)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
        }
    }

    private var platformChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "Tous", count: library.games.count, isSelected: platformFilter == nil, color: .accentColor) {
                    platformFilter = nil
                }
                ForEach(library.platforms) { platform in
                    chip(
                        title: platform.name,
                        count: platform.count,
                        isSelected: platformFilter == platform.id,
                        color: PlatformStyle.color(platform.id)
                    ) {
                        platformFilter = platformFilter == platform.id ? nil : platform.id
                    }
                }
            }
        }
    }

    private func chip(title: String, count: Int, isSelected: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)")
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? color : Color(uiColor: .secondarySystemBackground), in: Capsule())
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Trier par", selection: $sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                Toggle("Seulement les jeux copiés sur l'iPad", isOn: $onlyOnDevice)
            } label: {
                Label("Trier", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await library.refresh(using: settings.client) }
            } label: {
                Label("Actualiser", systemImage: "arrow.clockwise")
            }
            .disabled(library.isLoading || !settings.isConfigured)
        }
    }
}

struct GameCard: View {
    let game: Game

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var local: LocalStore
    @EnvironmentObject private var transfers: TransferManager

    var body: some View {
        let transfer = transfers.download(forPath: game.path)
        VStack(alignment: .leading, spacing: 8) {
            CoverView(game: game, client: settings.client)
                .overlay(alignment: .topTrailing) {
                    statusBadge(transfer: transfer)
                        .padding(8)
                }
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            Text(game.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .foregroundStyle(.primary)
            HStack(spacing: 6) {
                PlatformBadge(platform: game.platform)
                Spacer(minLength: 4)
                Text(Format.bytes(game.size))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let transfer, transfer.isActive {
                ProgressView(value: transfer.fraction)
                    .tint(PlatformStyle.color(game.platform))
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func statusBadge(transfer: Transfer?) -> some View {
        if local.contains(game) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color.green)
        } else if let transfer, transfer.isActive {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color.blue)
        } else if let transfer, transfer.isFailed {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color.orange)
        }
    }
}
