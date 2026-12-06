import Foundation

public enum ReenableBehavior: String, Equatable, Codable {
    case catchUp
    case skipMissed
}

/// Where to put the high-water mark when Enabled is turned back on.
/// `nil` means leave the saved mark untouched.
/// Skip missed never moves the mark backward.
public func rowIDAfterReenable(behavior: ReenableBehavior, saved: Int64?, currentMax: Int64) -> Int64? {
    switch behavior {
    case .catchUp:
        return nil
    case .skipMissed:
        return max(saved ?? currentMax, currentMax)
    }
}

public struct RelayPreferences: Equatable {
    public var enabled: Bool
    public var detailLevel: DetailLevel
    public var skipOneTimeCodes: Bool
    public var pollSeconds: Double
    public var showInDock: Bool
    public var launchAtLogin: Bool
    public var reenableBehavior: ReenableBehavior
    public var includeOutgoing: Bool
    public var outgoingTapbacks: Bool
    public var outgoingChats: OutgoingChatScope

    public static let defaults = RelayPreferences(
        enabled: true,
        detailLevel: .ping,
        skipOneTimeCodes: true,
        pollSeconds: 3,
        showInDock: true,
        launchAtLogin: true,
        reenableBehavior: .skipMissed,
        includeOutgoing: false,
        outgoingTapbacks: true,
        outgoingChats: .all
    )

    public enum Key {
        public static let enabled = "enabled"
        public static let detailLevel = "detailLevel"
        public static let skipOneTimeCodes = "skipOneTimeCodes"
        public static let pollSeconds = "pollSeconds"
        public static let showInDock = "showInDock"
        public static let launchAtLogin = "launchAtLogin"
        public static let reenableBehavior = "reenableBehavior"
        public static let includeOutgoing = "includeOutgoing"
        public static let outgoingTapbacks = "outgoingTapbacks"
        public static let outgoingChats = "outgoingChats"
        public static let lastForwardedAt = "lastForwardedAt"
    }

    public init(
        enabled: Bool,
        detailLevel: DetailLevel,
        skipOneTimeCodes: Bool,
        pollSeconds: Double,
        showInDock: Bool,
        launchAtLogin: Bool,
        reenableBehavior: ReenableBehavior,
        includeOutgoing: Bool,
        outgoingTapbacks: Bool,
        outgoingChats: OutgoingChatScope
    ) {
        self.enabled = enabled
        self.detailLevel = detailLevel
        self.skipOneTimeCodes = skipOneTimeCodes
        self.pollSeconds = pollSeconds
        self.showInDock = showInDock
        self.launchAtLogin = launchAtLogin
        self.reenableBehavior = reenableBehavior
        self.includeOutgoing = includeOutgoing
        self.outgoingTapbacks = outgoingTapbacks
        self.outgoingChats = outgoingChats
    }

    public static var registration: [String: Any] {
        [
            Key.enabled: defaults.enabled,
            Key.detailLevel: defaults.detailLevel.rawValue,
            Key.skipOneTimeCodes: defaults.skipOneTimeCodes,
            Key.pollSeconds: defaults.pollSeconds,
            Key.showInDock: defaults.showInDock,
            Key.launchAtLogin: defaults.launchAtLogin,
            Key.reenableBehavior: defaults.reenableBehavior.rawValue,
            Key.includeOutgoing: defaults.includeOutgoing,
            Key.outgoingTapbacks: defaults.outgoingTapbacks,
            Key.outgoingChats: defaults.outgoingChats.rawValue,
        ]
    }

    public static func load(from defaults: UserDefaults) -> RelayPreferences {
        let base = RelayPreferences.defaults
        let detailRaw = defaults.string(forKey: Key.detailLevel) ?? base.detailLevel.rawValue
        let behaviorRaw = defaults.string(forKey: Key.reenableBehavior) ?? base.reenableBehavior.rawValue
        let scopeRaw = defaults.string(forKey: Key.outgoingChats) ?? base.outgoingChats.rawValue
        let poll = double(defaults, Key.pollSeconds) ?? base.pollSeconds
        return RelayPreferences(
            enabled: bool(defaults, Key.enabled, fallback: base.enabled),
            detailLevel: DetailLevel(rawValue: detailRaw) ?? base.detailLevel,
            skipOneTimeCodes: bool(defaults, Key.skipOneTimeCodes, fallback: base.skipOneTimeCodes),
            pollSeconds: poll > 0 && poll <= 86_400 ? poll : base.pollSeconds,
            showInDock: bool(defaults, Key.showInDock, fallback: base.showInDock),
            launchAtLogin: bool(defaults, Key.launchAtLogin, fallback: base.launchAtLogin),
            reenableBehavior: ReenableBehavior(rawValue: behaviorRaw) ?? base.reenableBehavior,
            includeOutgoing: bool(defaults, Key.includeOutgoing, fallback: base.includeOutgoing),
            outgoingTapbacks: bool(defaults, Key.outgoingTapbacks, fallback: base.outgoingTapbacks),
            outgoingChats: OutgoingChatScope(rawValue: scopeRaw) ?? base.outgoingChats
        )
    }

    private static func bool(_ defaults: UserDefaults, _ key: String, fallback: Bool) -> Bool {
        guard let object = defaults.object(forKey: key) else { return fallback }
        if let value = object as? Bool { return value }
        if let number = object as? NSNumber { return number.boolValue }
        return fallback
    }

    private static func double(_ defaults: UserDefaults, _ key: String) -> Double? {
        guard let object = defaults.object(forKey: key) else { return nil }
        if let value = object as? Double { return value }
        if let number = object as? NSNumber { return number.doubleValue }
        return nil
    }

    public func write(to defaults: UserDefaults) {
        defaults.set(enabled, forKey: Key.enabled)
        defaults.set(detailLevel.rawValue, forKey: Key.detailLevel)
        defaults.set(skipOneTimeCodes, forKey: Key.skipOneTimeCodes)
        defaults.set(pollSeconds, forKey: Key.pollSeconds)
        defaults.set(showInDock, forKey: Key.showInDock)
        defaults.set(launchAtLogin, forKey: Key.launchAtLogin)
        defaults.set(reenableBehavior.rawValue, forKey: Key.reenableBehavior)
        defaults.set(includeOutgoing, forKey: Key.includeOutgoing)
        defaults.set(outgoingTapbacks, forKey: Key.outgoingTapbacks)
        defaults.set(outgoingChats.rawValue, forKey: Key.outgoingChats)
    }
}
