import SwiftUI

/// The welcome screen: the three ways to start a trip, and the latest trips.
struct HomeView: View {
    @Environment(TripStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(RenderEngine.self) private var engine
    @State private var pendingDelete: Trip?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                header
                hero
                creation
                recent
            }
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.xl)
        }
        .background(AppColors.background)
        .toolbar(.hidden, for: .navigationBar)
        .confirmTripDelete($pendingDelete, delete: delete)
    }

    private var header: some View {
        HStack(spacing: Spacing.s) {
            AppLogo(size: 48)
            Text("Travel Vlog")
                .font(.appTitle)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.xs)
            Button {
                router.showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .foregroundStyle(.primary)
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .glassSurface(Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(.top, Spacing.xs)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Spacer(minLength: 120)
            Text("Every journey has a story.")
                .font(.title2.weight(.semibold))
            Text("Turn your travels into beautiful animated memories.")
                .font(.subheadline)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .bottomLeading)
        .padding(Spacing.m)
        .background {
            Image("Hero")
                .resizable()
                .scaledToFill()
                // At accessibility sizes the text grows up into the bright sky, so the shade covers the whole picture.
                .overlay(typeSize.isAccessibilitySize
                         ? LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                         : LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom))
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var creation: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.s))
        return VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "Start a trip")
            layout {
                CreationCard(title: "Create a Trip", subtitle: "Add places and how you travelled.",
                             systemImage: "mappin.and.ellipse", tint: AppColors.accent, action: createTrip)
                CreationCard(title: "Create from Photos", subtitle: "Build it from where and when photos were taken.",
                             systemImage: "photo.on.rectangle.angled", tint: AppColors.sunset, action: createFromPhotos)
                CreationCard(title: "Record a Journey", subtitle: recordSubtitle,
                             systemImage: "record.circle", tint: AppColors.coral) { router.open(.recording) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Says when journeys recorded on the Apple Watch are waiting to become trips.
    private var recordSubtitle: String {
        switch WatchLink.shared.journeys.count {
        case 0: return "Follow your real route as you travel."
        case 1: return "A journey from your Apple Watch is ready."
        case let n: return "\(n) journeys from your Apple Watch are ready."
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "Your Trips", systemImage: "suitcase.fill") {
                if store.trips.count > 3 {
                    Button("See All") { router.tab = .trips }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Spacing.touch)
                }
            }
            if store.trips.isEmpty {
                ContentUnavailableView {
                    Label("No trips yet", systemImage: "map")
                } description: {
                    Text("Trips you make appear here, ready to edit or turn into a video again.")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.m)
                .background(AppColors.surface, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
            } else {
                ForEach(store.trips.prefix(3)) { trip in
                    TripCard(trip: trip) { open(trip) }
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
                        .contextMenu {
                            Button("Open", systemImage: "square.and.pencil") { open(trip) }
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = trip }
                        }
                        .accessibilityAction(named: "Delete") { pendingDelete = trip }
                }
            }
        }
    }

    private func delete(_ trip: Trip) {
        store.delete(trip.id)
        pendingDelete = nil
        Task { await engine.purgeUnusedPhotos(of: store) }
    }

    private func createTrip() {
        let trip = store.create(.blank(unit: settings.unit, shape: settings.shape))
        router.open(.editor(trip.id, .journey))
    }

    private func createFromPhotos() {
        let trip = store.create(.blank(unit: settings.unit, shape: settings.shape))
        router.open(.buildFromPhotos(trip.id))
    }

    private func open(_ trip: Trip) {
        router.open(.editor(trip.id, trip.doc.placedStops.count >= 2 ? .review : .journey))
    }
}

/// One of the three ways to start: an SF Symbol, a title and one line about it.
struct CreationCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Image(systemName: systemImage)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: Spacing.touch, height: Spacing.touch)
                    .background(tint.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(Spacing.s)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .accessibilityAddTraits(.isButton)
    }
}
