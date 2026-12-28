import SwiftUI

/// A short guide shown the first time the app opens, and again from Settings > How to Use Travel Vlog.
/// Five swipeable pages: what the app does, the three ways to start, photo locations, making the video, good to know.
struct WelcomeGuideView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private static let pageCount = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < Self.pageCount - 1 {
                    Button("Skip") { dismiss() }
                        .font(.body.weight(.semibold))
                        .frame(minWidth: Spacing.touch, minHeight: Spacing.touch)
                }
            }
            .frame(minHeight: Spacing.touch)
            .padding(.horizontal, Spacing.m)

            TabView(selection: $page) {
                welcome.tag(0)
                waysToStart.tag(1)
                photoLocations.tag(2)
                makingTheVideo.tag(3)
                goodToKnow.tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < Self.pageCount - 1 {
                    withAnimation(reduceMotion ? nil : .easeInOut) { page += 1 }
                } else {
                    dismiss()
                }
            } label: {
                Text(page < Self.pageCount - 1 ? "Next" : "Get Started")
                    .frame(maxWidth: .infinity, minHeight: Spacing.touch)
            }
            .primaryActionStyle()
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
        }
        .background(AppColors.background)
    }

    // MARK: - Pages

    private var welcome: some View {
        GuidePage {
            Image("Hero")
                .resizable()
                .scaledToFill()
                .frame(height: 200)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .accessibilityHidden(true)
            HStack(spacing: Spacing.s) {
                AppLogo(size: 48)
                Text("Welcome to Travel Vlog")
                    .font(.title.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Text("Turn a trip into a short animated video. A car, train, plane or boat travels the map from place to place and stops at each one to show your photos.")
                .font(.body)
            Text("Swipe or tap Next for a quick tour. It takes under a minute.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var waysToStart: some View {
        GuidePage(title: "Three ways to start") {
            GuideRow(systemImage: "mappin.and.ellipse", tint: AppColors.accent, title: "Create a Trip",
                     text: "Type the towns, addresses or landmarks you visited and choose how you travelled between them.")
            GuideRow(systemImage: "photo.on.rectangle.angled", tint: AppColors.sunset, title: "Create from Photos",
                     text: "Pick photos from your trip. Travel Vlog reads where and when each was taken and builds the route for you.")
            GuideRow(systemImage: "record.circle", tint: AppColors.coral, title: "Record a Journey",
                     text: "Start recording when you set off on a road trip, a hike or a bike ride. Your real route is followed with GPS, then turned into a trip.")
            Text("All three are on the Home screen. Your trips are saved on the Trips tab.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var photoLocations: some View {
        GuidePage(title: "Photos need their location") {
            GuideRow(systemImage: "camera", tint: AppColors.accent, title: "Turn on location for the Camera",
                     text: "In iPhone Settings, go to Privacy & Security > Location Services > Camera and choose While Using the App. New photos then remember where they were taken.")
            GuideRow(systemImage: "location", tint: AppColors.teal, title: "Keep it when picking photos",
                     text: "In the photo picker, tap Options at the top and make sure Location is on.")
            GuideRow(systemImage: "hand.tap", tint: AppColors.sunset, title: "No location? No problem",
                     text: "You can still add any photo to a place by hand on a trip's Photos step.")
        }
    }

    private var makingTheVideo: some View {
        GuidePage(title: "Check it, then make the video") {
            GuideRow(systemImage: "list.number", tint: AppColors.accent, title: "Go through the steps",
                     text: "Places, Transport, Photos, Review and Video. Tap any step at the top to go back to it.")
            GuideRow(systemImage: "hand.draw", tint: AppColors.teal, title: "Fix it on the map",
                     text: "On Review, drag a pin to move a place, or tap a route to change the vehicle.")
            GuideRow(systemImage: "film", tint: AppColors.sunset, title: "Create Video",
                     text: "On the Video step, choose the shape and look, then tap Create Video. Keep Travel Vlog open until it's finished.")
            GuideRow(systemImage: "square.and.arrow.down", tint: AppColors.coral, title: "Save or share",
                     text: "Save the video to Photos, or share it straight to Instagram, TikTok, YouTube or Messages.")
        }
    }

    private var goodToKnow: some View {
        GuidePage(title: "Good to know") {
            GuideRow(systemImage: "lock.shield", tint: AppColors.teal, title: "Your photos stay on your iPhone",
                     text: "Nothing is uploaded. Travel Vlog only asks to add your finished videos to Photos.")
            GuideRow(systemImage: "location.circle", tint: AppColors.accent, title: "Location only while recording",
                     text: "Allow location when you record a journey. It is used only while a recording is running.")
            GuideRow(systemImage: "wifi.slash", tint: AppColors.sunset, title: "Works offline",
                     text: "The world map is built in. Street addresses and close-ups in towns need a connection.")
            GuideRow(systemImage: "gearshape", tint: AppColors.coral, title: "See this again",
                     text: "Open Settings from the gear on the Home screen and tap How to Use Travel Vlog.")
        }
    }
}

/// One page of the guide: scrolls when the text is large, so nothing is cut off at accessibility sizes.
private struct GuidePage<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let title {
                    Text(title)
                        .font(.title.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            // Room above the page dots.
            .padding(.bottom, Spacing.xl + Spacing.l)
        }
    }
}

/// An icon in a tinted circle, a short title and a sentence or two.
private struct GuideRow: View {
    let systemImage: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: Spacing.touch, height: Spacing.touch)
                .background(tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).font(.headline)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WelcomeGuideView()
}
