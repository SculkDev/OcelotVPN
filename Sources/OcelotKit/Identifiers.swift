import Foundation

/// Identifiers shared between the app and the privileged helper.
public enum OcelotIDs {
    public static let appBundleID = "org.openconnect.Ocelot"
    public static let helperBundleID = "org.openconnect.Ocelot.Helper"

    /// Mach service the helper listens on; must match the helper's launchd plist.
    public static let machServiceName = helperBundleID

    /// Bumped whenever the helper's XPC surface changes. The app compares this
    /// against the installed helper and offers to re-install on mismatch.
    public static let helperVersion = "2.0.0"

    /// Name of the launchd plist inside `Contents/Library/LaunchDaemons`.
    public static let daemonPlistName = helperBundleID + ".plist"
}
