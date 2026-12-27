import ActivityKit
import Foundation

/// The chicken in the oven, on the Lock Screen. Shared by the app, which starts it, and the widget, which draws it.
struct CookingActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {}  // nothing changes: the clock runs by itself
    let title: String
    let start: Date
    let end: Date
}
