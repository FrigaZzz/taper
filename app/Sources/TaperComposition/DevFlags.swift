import Foundation

/// Dev-only switches shared by Taper.app and taper-mcp through one defaults domain (`io.taper.dev`),
/// so the Settings toggle reaches the separate taper-mcp process without IPC.
public enum DevFlags {
    public static let suite = "io.taper.dev"
    /// Feature flag: reveals Settings ▸ Developer. `defaults write io.taper.dev developerMode -bool true`
    public static let developerModeKey = "developerMode"
    /// taper-mcp tools work only while this is on. Off by default.
    public static let mcpEnabledKey = "devMCPEnabled"

    public static var defaults: UserDefaults { UserDefaults(suiteName: suite) ?? .standard }
    public static var developerMode: Bool { defaults.bool(forKey: developerModeKey) }
    public static var mcpEnabled: Bool { defaults.bool(forKey: mcpEnabledKey) }
}
