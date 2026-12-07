import Foundation

public enum LivePhotoError: LocalizedError {
    case unreadable(String)
    case metadata(String)
    case writer(String)
    case badTiming(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let m): return "Can't read the input: \(m)"
        case .metadata(let m): return "Live Photo metadata: \(m)"
        case .writer(let m): return "Writing the movie failed: \(m)"
        case .badTiming(let m): return m
        }
    }
}
