import SwiftUI

/// Step 2: how you travelled between each pair of places. Every vehicle the renderer can draw is offered.
struct TransportStepView: View {
    @Binding var doc: TripDoc
    @Environment(RenderEngine.self) private var engine

    var body: some View {
        List {
            Section {
                Text("Choose how you travelled each part of the trip. The video shows that vehicle on the route.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(doc.modes.indices), id: \.self) { leg in
                if leg + 1 < doc.stops.count {
                    Section {
                        if doc.isPassThrough(leg) {
                            Label("Continues the way you arrived, through \(name(leg)).", systemImage: "arrow.triangle.turn.up.right.circle")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            ModePicker(selection: Binding(get: { TravelMode(name: doc.modes[leg]) },
                                                          set: { doc.setMode($0, forLeg: leg) }),
                                       journey: "\(name(leg)) to \(name(leg + 1))")
                        }
                        if let note = engine.state.legs[safe: leg]?.note, !note.isEmpty {
                            Label(note + " Add a place on the way and set it to Only Pass Through to shape it.", systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(name(leg)) → \(name(leg + 1))").textCase(nil)
                            Spacer()
                            if let km = engine.state.legs[safe: leg]?.km, !km.isEmpty {
                                Text(km).monospacedDigit().textCase(nil)
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func name(_ i: Int) -> String {
        let n = doc.stops[safe: i]?.name ?? ""
        return n.isEmpty ? "Place \(i + 1)" : n
    }
}

/// The vehicles as a grid of large buttons, each with its icon and name.
struct ModePicker: View {
    @Binding var selection: TravelMode
    let journey: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: Spacing.xs)], spacing: Spacing.xs) {
            ForEach(TravelMode.allCases) { mode in
                let on = mode == selection
                Button { selection = mode } label: {
                    VStack(spacing: Spacing.xxs) {
                        Image(systemName: mode.systemImage).font(.title2)
                        Text(mode.title).font(.footnote.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(on ? AppColors.accentFill : AppColors.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint("Travel from \(journey) by \(mode.title.lowercased())")
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}
