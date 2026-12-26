import os

/// The app's log, kept on the phone by iOS. Nothing here is sent anywhere.
///
/// To read it, connect the phone to a Mac and open Console.app, or run
/// `log stream --predicate 'subsystem == "net.reuteras.roughlythere"'` for a simulator.
///
/// Never log a position, a place or route name, a message or a key. Mark IDs `.private`: iOS then hides
/// them unless a debug profile is installed. Anything about where the person is, such as arriving at a
/// place, goes at `.debug`, which iOS doesn't store: it only shows while someone is watching.
enum Log {
    private static let subsystem = "net.reuteras.roughlythere"

    /// Checks: answering, declining, and why a check was left unanswered.
    static let checks = Logger(subsystem: subsystem, category: "checks")
    /// Push notifications: registration and background wake-ups.
    static let push = Logger(subsystem: subsystem, category: "push")
    /// Talking to the server: the pair, the stored status, the device token.
    static let sync = Logger(subsystem: subsystem, category: "sync")
    /// Saving settings and keys on the phone.
    static let storage = Logger(subsystem: subsystem, category: "storage")
    /// Location permission, positions that didn't come, and watched regions.
    static let location = Logger(subsystem: subsystem, category: "location")
}
