// CowbellCore — shared constants and the ring-event payload used by both
// the MCP server (poster) and the menu bar app (observer).

import Foundation

/// Namespace for Cowbell's distributed-notification contract.
public enum Cowbell {
    /// The distributed notification name that the MCP server posts and the
    /// menu bar app observes. Using `DistributedNotificationCenter` means
    /// the server and the app are fully decoupled processes — the app just
    /// needs to be running for the bell to ring.
    public static let notificationName = "com.cowbell.ring"

    /// The userInfo key under which the `RingEvent` JSON dictionary travels.
    public static let payloadKey = "ringEvent"

    /// A `Notification.Name` for convenience registration.
    public static let distributedNotificationName =
        Notification.Name(rawValue: notificationName)
}

/// Severity / flavour of a ring. Maps to the system notification's look.
public enum RingLevel: String, Codable, Sendable, CaseIterable {
    case info
    case success
    case warning
    case error

    public var emoji: String {
        switch self {
        case .info:    return "🔔"
        case .success: return "🔔"
        case .warning: return "⚠️🔔"
        case .error:   return "🚨🔔"
        }
    }

    public var label: String {
        switch self {
        case .info:    return "Info"
        case .success: return "Success"
        case .warning: return "Warning"
        case .error:   return "Error"
        }
    }
}

/// The payload sent from the MCP server to the menu bar app.
///
/// Encoded as JSON and carried in the distributed notification's `userInfo`
/// (property-list compatible: String keys, String/Number values). The `Date`
/// is serialised with the `.iso8601` strategy so it survives the plist round
/// trip as a plain string.
public struct RingEvent: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public var message: String
    public var title: String
    public var level: RingLevel
    public var agentName: String?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        message: String,
        title: String = "Task Complete",
        level: RingLevel = .success,
        agentName: String? = nil,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.message = message
        self.title = title
        self.level = level
        self.agentName = agentName
        self.timestamp = timestamp
    }

    // MARK: - Distributed-notification encoding

    /// Encode as a property-list-compatible `[String: Any]` suitable for
    /// `DistributedNotificationCenter.postNotificationName(userInfo:)`.
    public var plistPayload: [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            // Fallback: at least carry the message string.
            return [
                Cowbell.payloadKey: [
                    "message": message,
                    "title": title,
                    "level": level.rawValue,
                    "timestamp": ISO8601DateFormatter().string(from: timestamp),
                    "id": id.uuidString,
                ] as [String: Any]
            ]
        }
        return [Cowbell.payloadKey: dict]
    }

    /// Decode a `RingEvent` from a received (distributed) notification.
    public static func from(_ notification: Notification) -> RingEvent? {
        guard let userInfo = notification.userInfo,
              let raw = userInfo[Cowbell.payloadKey] else {
            return nil
        }

        // The userInfo value may arrive as [String: Any] or as NSData-backed
        // NSDictionary. Normalise back to JSON data and decode.
        let data: Data?
        if let dict = raw as? [String: Any] {
            data = try? JSONSerialization.data(withJSONObject: dict)
        } else if let nsDict = raw as? NSDictionary {
            data = try? JSONSerialization.data(withJSONObject: nsDict)
        } else {
            data = nil
        }
        guard let data else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(RingEvent.self, from: data)
    }
}

// MARK: - Convenience poster

public extension RingEvent {
    /// Post this ring as a distributed notification so any running
    /// `Cowbell.app` picks it up. Returns `true` if posted successfully.
    @discardableResult
    func post() -> Bool {
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(
            Cowbell.distributedNotificationName,
            object: nil,
            userInfo: plistPayload,
            deliverImmediately: true
        )
        return true
    }
}