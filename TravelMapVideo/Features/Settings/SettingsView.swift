import CoreLocation
import PhotosUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoProblem: String?

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Spacing.m) {
                        profileImage
                        VStack(alignment: .leading, spacing: 8) {
                            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                                Text(settings.profilePhoto == nil ? "Choose a photo" : "Change photo")
                            }
                            .frame(minHeight: Spacing.touch)
                            if settings.profilePhoto != nil {
                                Button("Remove", role: .destructive) { settings.profilePhoto = nil }
                                    .frame(minHeight: Spacing.touch)
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    if let photoProblem {
                        Text(photoProblem).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Your photo")
                } footer: {
                    Text("Optional. Turn it on for a trip on its Video step, and it rides above the vehicle in the preview and the video.")
                }
                .onChange(of: pickedPhoto) { _, item in
                    guard let item else { return }
                    Task {
                        defer { pickedPhoto = nil }
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let jpeg = await Task.detached(operation: { AppSettings.profileJPEG(from: data) }).value else {
                            photoProblem = "That photo couldn't be opened. Try another one."
                            return
                        }
                        photoProblem = nil
                        settings.profilePhoto = jpeg
                    }
                }
                Section("Appearance") {
                    SwiftUI.Picker("Appearance", selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    SwiftUI.Picker("Distances", selection: $settings.unit) {
                        Text("Kilometres").tag("km")
                        Text("Miles").tag("mi")
                    }
                    SwiftUI.Picker("Video shape", selection: $settings.shape) {
                        Text("Tall (Reels, TikTok)").tag("tall")
                        Text("Square").tag("square")
                        Text("Landscape (YouTube)").tag("wide")
                    }
                } header: {
                    Text("New trips")
                } footer: {
                    Text("Each trip can still be changed on its Video step.")
                }
                Section {
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .frame(minHeight: Spacing.touch)
                } header: {
                    Text("Permissions")
                } footer: {
                    Text("Location is used only while you record a journey. Photos are added to your library only when you save a video.")
                }
                Section("Privacy") {
                    Text("Your photos and their locations stay on this iPhone and are not uploaded. Street addresses are looked up with Apple Maps, and a famous place you pick may get a photo from Wikipedia, credited on the picture.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Map: NASA Earth Observatory; close-ups in towns: Apple Maps. Roads and railways: Natural Earth; streets in towns: Apple Maps. Places: GeoNames and Apple Maps. Landmark photos: Wikimedia Commons. Street views: Apple Maps Look Around. Distances follow the drawn line, so they are estimates.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    @ViewBuilder private var profileImage: some View {
        if let data = settings.profilePhoto, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .accessibilityLabel("Your photo")
        } else {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .frame(width: 64, height: 64)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}
