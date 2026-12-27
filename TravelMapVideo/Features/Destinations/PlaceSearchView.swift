import SwiftUI

/// Finds a place: towns from the bundled list work offline; street addresses and landmarks come from Apple Maps.
/// A pasted Google Maps link or "48.85, 2.35" works too.
struct PlaceSearchView: View {
    let title: String
    let onPick: (Place) -> Void
    @Environment(RenderEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var problem: String?
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if query.trimmed.count < 2 {
                    Section {
                        Label("Type a town, such as Lisbon", systemImage: "building.2")
                        Label("Or a street address or a famous place", systemImage: "mappin.and.ellipse")
                        Label("Or paste a Google Maps link or coordinates", systemImage: "link")
                    } footer: {
                        Text("Towns work without a connection. Addresses and landmarks are looked up with Apple Maps.")
                    }
                    .foregroundStyle(.secondary)
                } else if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(AppColors.coral)
                } else {
                    ForEach(results) { place in
                        Button {
                            onPick(place)
                            dismiss()
                        } label: {
                            HStack(spacing: Spacing.s) {
                                Image(systemName: place.poi == true ? "star.circle.fill" : "mappin.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(place.poi == true ? AppColors.sunset : AppColors.accent)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).foregroundStyle(.primary)
                                    if let sub = place.sub, !sub.isEmpty {
                                        Text(sub).font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: Spacing.touch, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .overlay {
                if searching && results.isEmpty {
                    ProgressView("Searching…")
                } else if !searching && problem == nil && results.isEmpty && query.trimmed.count >= 2 {
                    ContentUnavailableView("No match", systemImage: "magnifyingglass",
                                           description: Text("Check the spelling, try a nearby town, or paste a Google Maps link."))
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Town, address or link")
            .autocorrectionDisabled()
            .modifier(FocusSearchOnAppear())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .task(id: query) { await search() }
        }
    }

    private func search() async {
        let q = query.trimmed
        guard q.count >= 2 else {
            results = []
            problem = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(300))   // wait for a pause in typing
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await engine.search(q)
            guard !Task.isCancelled else { return }
            results = found
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            problem = error.localizedDescription
        }
    }
}

/// Puts the cursor in the search field when the sheet opens, so typing can start at once. iOS 18 and newer;
/// on iOS 17 the field is tapped first, as before.
private struct FocusSearchOnAppear: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .searchFocused($focused)
                .task {
                    // Wait for the sheet to finish appearing, or the focus is dropped.
                    try? await Task.sleep(for: .milliseconds(450))
                    focused = true
                }
        } else {
            content
        }
    }
}
