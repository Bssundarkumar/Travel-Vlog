import SwiftUI

/// Create from Photos: pick photos, and the renderer orders them by time, groups them into places by their saved
/// location, guesses the vehicles and attaches the photos. The result opens in Review, where all of it can be changed.
struct BuildFromPhotosView: View {
    let tripID: UUID
    @Environment(TripStore.self) private var store
    @Environment(RenderEngine.self) private var engine
    @Environment(AppRouter.self) private var router
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                Image(systemName: "photo.stack")
                    .font(.system(size: 56, weight: .regular))
                    .foregroundStyle(AppColors.sunset)
                    .padding(.top, Spacing.xl)
                    .accessibilityHidden(true)
                VStack(spacing: Spacing.xs) {
                    Text("Create from Photos").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text("Choose photos from your trip. Travel Vlog reads where and when each was taken, puts the places in order and guesses how you travelled. You can change all of it afterwards.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Label("Choose up to 400 photos. More photos give a better route.", systemImage: "checkmark.circle")
                    Label("Photos need their location. In the picker, tap Options and turn on Location if it is off.", systemImage: "location")
                    Label("Your photos stay on this iPhone.", systemImage: "lock")
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
                .background(AppColors.surface, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))

                if let problem {
                    MessageBanner(text: problem, systemImage: "exclamationmark.triangle.fill")
                }
                if working {
                    VStack(spacing: Spacing.xs) {
                        ProgressView()
                        Text(engine.busyText ?? "Working out your trip…").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button(action: choose) {
                    Label("Choose Photos", systemImage: "photo.badge.plus").frame(maxWidth: .infinity, minHeight: Spacing.touch)
                }
                .primaryActionStyle()
                .disabled(working)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.xl)
        }
        .background(AppColors.background)
        .navigationTitle("From Photos")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            if !router.isOpen(tripID) { store.discardIfEmpty(tripID) }
        }
    }

    private func choose() {
        guard let trip = store.trip(tripID) else { return }
        working = true
        problem = nil
        Task {
            if engine.loadedTripID != tripID { await engine.show(tripID, doc: trip.doc) }
            let result = await engine.buildFromPhotos()
            working = false
            if result.built {
                router.replaceTop(with: .editor(tripID, .review))
            } else if !result.message.isEmpty {
                problem = result.message
            }
        }
    }
}
