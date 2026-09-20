import Foundation

/// Dotted numeric version comparison.
///
/// Comparing these as strings gets 1.10 and 1.9 backwards, which would either
/// nag users forever or never tell them an update exists — and both failures
/// are quiet.
public enum VersionNumber {
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        compare(candidate, current) > 0
    }

    /// Returns a negative number if `left` sorts before `right`, 0 if equal.
    public static func compare(_ left: String, _ right: String) -> Int {
        let a = components(of: left)
        let b = components(of: right)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }

    /// Ignores anything that is not a number, so "1.2.0-beta3" compares as
    /// 1.2.0 rather than failing outright.
    private static func components(of version: String) -> [Int] {
        version.split(whereSeparator: { !$0.isNumber })
            .map { Int($0) ?? 0 }
    }
}
