import MapKit
import SwiftUI

/// A saved trip: a small map of the route, its name, dates and places, and a way back into editing.
struct TripCard: View {
    let trip: Trip
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: open) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.s))
            layout {
                RoutePreview(stops: trip.doc.placedStops, size: CGSize(width: 96, height: 96))
                TripSummaryText(doc: trip.doc, showContinue: true)
                Spacer(minLength: 0)
            }
            .padding(Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the trip so you can keep editing it")
    }
}

/// Name, dates, route and number of places of a trip.
struct TripSummaryText: View {
    let doc: TripDoc
    var showContinue = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(doc.displayTitle)
                .font(.cardTitle)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Group {
                if let dates = TripFormat.dates(doc) {
                    Label(dates, systemImage: "calendar")
                }
                if let route = doc.routeName, doc.title.trimmed.isEmpty == false {
                    Label(route, systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                Label(TripFormat.places(doc.destinationCount), systemImage: "mappin.and.ellipse")
            }
            .font(.detail)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            if showContinue {
                Text("Continue editing")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.accent)
                    .padding(.top, Spacing.xxs)
            }
        }
    }
}

/// An Apple Maps picture of the route, or a calm placeholder when there is no route or no connection.
struct RoutePreview: View {
    let stops: [Stop]
    let size: CGSize
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    private var coordinates: [CLLocationCoordinate2D] { stops.compactMap(\.coordinate) }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [AppColors.ocean.opacity(0.25), AppColors.teal.opacity(0.2)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "map").font(.title2).foregroundStyle(AppColors.accent)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
        .task(id: coordinates.map { "\($0.latitude),\($0.longitude)" }.joined() + "\(scheme == .dark)") {
            image = coordinates.isEmpty ? nil
                : await RouteSnapshot.image(for: coordinates, size: size, dark: scheme == .dark)
        }
    }
}
