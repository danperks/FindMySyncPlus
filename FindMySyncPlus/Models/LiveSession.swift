import Foundation

/// Pure helpers for MQTT live mode (`{prefix}live`).
///
/// Live mode keeps Find My open so caches stay warm between rapid syncs. Apple's Find My
/// app stops refreshing `Devices.data` after roughly five minutes of continuous runtime,
/// so live sessions must periodically quit and relaunch it instead of holding one process
/// open for the whole session.
enum LiveSession {
    /// Default duration when a request omits `seconds`.
    nonisolated static let defaultSeconds: TimeInterval = 120
    nonisolated static let minSeconds: TimeInterval = 15
    nonisolated static let maxSeconds: TimeInterval = 3600

    /// How long Find My may stay open continuously before a quit/relaunch cycle.
    /// Kept under Apple's ~5 minute freeze window observed in production.
    nonisolated static let maxContinuousFindMySeconds: TimeInterval = 240

    /// Sync cadence while a live session is active.
    nonisolated static let pollIntervalSeconds: TimeInterval = 30

    /// Brief pause after terminating Find My before relaunching during a cycle.
    nonisolated static let cycleRelaunchDelaySeconds: TimeInterval = 1

    nonisolated static func liveTopic(prefix: String) -> String {
        let trimmed = prefix.hasSuffix("/") ? prefix : prefix + "/"
        return trimmed + "live"
    }

    /// Clamp a requested live duration into the allowed range.
    nonisolated static func clampSeconds(_ raw: TimeInterval) -> TimeInterval {
        min(max(raw, minSeconds), maxSeconds)
    }

    /// Extend (never shorten) an active live deadline from a new request.
    nonisolated static func extendedUntil(current: Date?,
                                          requestedSeconds: TimeInterval,
                                          now: Date = Date()) -> Date {
        let candidate = now.addingTimeInterval(clampSeconds(requestedSeconds))
        guard let current else { return candidate }
        return max(current, candidate)
    }

    /// Whether Find My has been open long enough that a cycle is required.
    nonisolated static func needsFindMyCycle(openedAt: Date?,
                                             now: Date = Date(),
                                             maxContinuous: TimeInterval = maxContinuousFindMySeconds) -> Bool {
        guard let openedAt else { return false }
        return now.timeIntervalSince(openedAt) >= maxContinuous
    }

    struct Request: Equatable {
        let seconds: TimeInterval
        let who: String?
    }

    /// Parse a live MQTT payload. Accepts JSON `{"seconds":120,"who":"..."}`, a bare
    /// number string, or an empty/unknown body (falls back to the default duration).
    nonisolated static func parseRequest(payload: String) -> Request {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Request(seconds: defaultSeconds, who: nil)
        }

        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let seconds: TimeInterval
            if let n = obj["seconds"] as? Double {
                seconds = n
            } else if let n = obj["seconds"] as? Int {
                seconds = TimeInterval(n)
            } else if let s = obj["seconds"] as? String, let n = Double(s) {
                seconds = n
            } else {
                seconds = defaultSeconds
            }
            let who = (obj["who"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Request(seconds: clampSeconds(seconds),
                           who: (who?.isEmpty == false) ? who : nil)
        }

        if let n = Double(trimmed) {
            return Request(seconds: clampSeconds(n), who: nil)
        }

        return Request(seconds: defaultSeconds, who: nil)
    }
}
