import SwiftUI

/// Step 3: photos for each place (up to 5, shown when the journey arrives there) and photos from the road
/// (up to 30, placed along the route by the location saved in each photo).
struct PhotosStepView: View {
    @Binding var doc: TripDoc
    @Environment(RenderEngine.self) private var engine

    private var allIDs: [String] { doc.stops.flatMap(\.photos) + doc.shots.map(\.id) }
    private var busy: Bool { engine.busyText != nil }

    var body: some View {
        List {
            ForEach(Array(doc.stops.indices), id: \.self) { i in
                let stop = doc.stops[i]
                if stop.isPlaced && !doc.isPassThrough(i) {
                    Section {
                        ForEach(Array(stop.photos.enumerated()), id: \.element) { n, id in
                            photoRow(id: id, number: n + 1, of: stop.photos.count, place: stop.name, stopIndex: i)
                        }
                        Button {
                            Task { await engine.addPhotos(toStop: i) }
                        } label: {
                            Label(stop.photos.isEmpty ? "Add Photos" : "Add More Photos", systemImage: "photo.badge.plus")
                                .frame(minHeight: Spacing.touch)
                        }
                        .disabled(stop.photos.count >= 5 || busy)
                        Button {
                            Task { await engine.addStreetView(toStop: i) }
                        } label: {
                            Label("Add Street View", systemImage: "binoculars").frame(minHeight: Spacing.touch)
                        }
                        .disabled(stop.photos.count >= 5 || busy)
                    } header: {
                        Text(stop.name).textCase(nil).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    } footer: {
                        Text(stop.photos.count >= 5 ? "This place has the most photos it can hold (5)."
                                                    : "Up to 5 photos. They appear when the journey reaches \(stop.name). Street view is a picture from Apple Maps Look Around, where it is available.")
                    }
                }
            }

            Section {
                Button {
                    Task { await engine.addTripPhotos() }
                } label: {
                    Label("Add Photos from the Road", systemImage: "photo.stack").frame(minHeight: Spacing.touch)
                }
                .disabled(doc.shots.count >= 30 || busy || doc.placedStops.count < 2)
                ForEach(doc.shots, id: \.id) { shot in shotRow(shot) }
            } header: {
                Text("Photos from the road").textCase(nil).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            } footer: {
                Text("Add pictures from anywhere on the trip, up to 30. If a photo has its location saved, it pops up when the journey reaches that spot.")
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if doc.placedStops.isEmpty {
                ContentUnavailableView("Choose your places first", systemImage: "mappin.slash",
                                       description: Text("Photos are added to the places of your trip."))
            }
        }
        .task(id: allIDs) { await engine.loadThumbnails(allIDs) }
    }

    private func photoRow(id: String, number: Int, of count: Int, place: String, stopIndex: Int) -> some View {
        HStack(spacing: Spacing.s) {
            PhotoThumb(image: engine.thumbnails[id])
            TextField("Caption (optional)", text: Binding(get: { doc.captions[id] ?? "" }, set: { doc.setCaption($0, for: id) }))
                .font(.subheadline)
                .frame(minHeight: Spacing.touch)
                .accessibilityLabel("Caption for photo \(number) of \(place)")
            Menu {
                Button("Move Earlier", systemImage: "arrow.up") { doc.movePhoto(id, inStop: stopIndex, by: -1) }.disabled(number == 1)
                Button("Move Later", systemImage: "arrow.down") { doc.movePhoto(id, inStop: stopIndex, by: 1) }.disabled(number == count)
                Divider()
                Button("Remove Photo", systemImage: "trash", role: .destructive) { doc.removePhoto(id) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: Spacing.touch, height: Spacing.touch)
            }
            .accessibilityLabel("Options for photo \(number) of \(place)")
        }
        .accessibilityElement(children: .contain)
    }

    private func shotRow(_ shot: Shot) -> some View {
        let info = engine.state.shots.first { $0.id == shot.id }
        return HStack(spacing: Spacing.s) {
            PhotoThumb(image: engine.thumbnails[shot.id])
            VStack(alignment: .leading, spacing: 2) {
                Text(info?.text ?? "").font(.subheadline)
                if info?.needs == true {
                    Text("Choose a place for this photo").font(.footnote).foregroundStyle(AppColors.coral)
                }
            }
            Spacer(minLength: 0)
            Menu {
                Section("Show at a place") {
                    ForEach(Array(doc.stops.indices), id: \.self) { k in
                        if doc.stops[k].isPlaced && !doc.isPassThrough(k) {
                            Button(doc.stops[k].name) { doc.assignShot(shot.id, toStop: k) }
                                .disabled(doc.stops[k].photos.count >= 5)
                        }
                    }
                }
                Button("Remove Photo", systemImage: "trash", role: .destructive) { doc.removePhoto(shot.id) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: Spacing.touch, height: Spacing.touch)
            }
            .accessibilityLabel("Options for this photo")
        }
        .accessibilityElement(children: .contain)
    }
}

struct PhotoThumb: View {
    let image: UIImage?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                AppColors.raised.overlay(ProgressView())
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }
}
