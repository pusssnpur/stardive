import Foundation

/// The App Group shared by the app and its widgets.
enum AppGroup {
    /// The App Group identifier, from the app's Info.plist.
    static var id: String {
        (Bundle.main.object(forInfoDictionaryKey: "StardiveAppGroup") as? String)
            ?? "group.com.example.stardive"
    }

    /// The defaults shared by the app and its widgets, or nil when the App Group
    /// is not available.
    static var defaults: UserDefaults? {
        UserDefaults(suiteName: id)
    }
}
