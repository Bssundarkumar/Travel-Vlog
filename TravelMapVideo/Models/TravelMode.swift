import Foundation

/// The vehicles the renderer can draw, in its own order. The raw values are the renderer's names.
enum TravelMode: String, CaseIterable, Identifiable {
    case plane, car, bus, train, bike, ship, walk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plane: return "Plane"
        case .car: return "Car"
        case .bus: return "Bus"
        case .train: return "Train"
        case .bike: return "Motorbike"
        case .ship: return "Ship"
        case .walk: return "Walk"
        }
    }

    var systemImage: String {
        switch self {
        case .plane: return "airplane"
        case .car: return "car.fill"
        case .bus: return "bus.fill"
        case .train: return "tram.fill"
        case .bike: return "motorcycle"
        case .ship: return "ferry.fill"
        case .walk: return "figure.walk"
        }
    }

    init(name: String) { self = TravelMode(rawValue: name) ?? .car }
}
