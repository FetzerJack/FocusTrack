import Foundation

/// One emission from `FocusMonitor`. Stores the **raw** window title;
/// dedup compares the normalized form (see `TitleNormalizer`).
struct FocusEvent: Equatable {
    let bundleId: String
    let windowTitle: String
    let timestamp: Date
}
