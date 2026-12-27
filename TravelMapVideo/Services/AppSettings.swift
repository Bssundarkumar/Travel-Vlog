import Observation
import SwiftUI

/// The few preferences the app has, kept in UserDefaults.
@Observable
@MainActor
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { self == .system ? "Automatic" : self == .light ? "Light" : "Dark" }
        var colorScheme: ColorScheme? { self == .system ? nil : self == .light ? .light : .dark }
    }

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    /// "km" or "mi", for new trips.
    var unit: String { didSet { defaults.set(unit, forKey: "unit") } }
    /// "tall", "square" or "wide", for new trips.
    var shape: String { didSet { defaults.set(shape, forKey: "shape") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        unit = defaults.string(forKey: "unit") ?? (Locale.current.measurementSystem == .metric ? "km" : "mi")
        shape = defaults.string(forKey: "shape") ?? "tall"
    }
}
