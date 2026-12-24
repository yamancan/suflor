import Foundation

/// Where things are kept on this Mac. The briefs are the user's own files, see `Brief.home`.
enum Store {
    /// Checks get a folder and settings of their own, so they can never touch his.
    static let home =
        (isCheck
            ? FileManager.default.temporaryDirectory.appendingPathComponent("suflor-check-\(getpid())")
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Suflor"))
    /// One folder a call: events.jsonl, and audio when it was recorded.
    static let sessions = home.appendingPathComponent("sessions")
    /// The name of the brief in use.
    static var chosen: String {
        get { isCheck ? checking : UserDefaults.standard.string(forKey: "brief") ?? "" }
        set { if isCheck { checking = newValue } else { UserDefaults.standard.set(newValue, forKey: "brief") } }
    }
    private static var checking = ""
}

/// Something went wrong, in one short line he can act on.
struct Trouble: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
