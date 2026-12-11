import AppKit

enum FindMyRefresher {
    static let bundleID = "com.apple.findmy"

    /// Launch Find My, wait for caches to refresh, then quit it.
    /// Used by normal polling runs when `autoLaunchKillFindMy` is on.
    static func refreshBlocking(logger: LogStore, enabled: Bool, waitSeconds: TimeInterval = 10) async {
        guard enabled else { return }
        let secs = max(0, waitSeconds)
        logger.debug("Refreshing Find My caches by launching and killing the app (blocking \(Int(secs))s)")

        guard await ensureRunning(logger: logger) else { return }

        await sleepCancellable(seconds: min(max(0, waitSeconds), 30))
        await terminateAsync(logger: logger)
    }

    /// Launch Find My if it is not already running. Does not quit it.
    /// Used by live mode so caches stay warm between rapid syncs.
    @discardableResult
    static func ensureRunning(logger: LogStore) async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        if !running.isEmpty {
            logger.debug("Find My already running")
            return true
        }

        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            logger.warn("Find My app not found")
            return false
        }

        do {
            _ = try await openApplicationAsync(at: url)
            logger.info("Find My launched hidden")
            return true
        } catch {
            logger.warn("Launch Find My failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Quit Find My, pause briefly, relaunch, and wait for a fresh cache write.
    ///
    /// Live sessions call this on a schedule so Find My never stays open long enough
    /// for Apple's ~5 minute freeze of `Devices.data`.
    static func cycleForLive(logger: LogStore, waitSeconds: TimeInterval) async {
        logger.info("Cycling Find My to keep live location updates fresh")
        await terminateAsync(logger: logger)
        await sleepCancellable(seconds: LiveSession.cycleRelaunchDelaySeconds)
        guard await ensureRunning(logger: logger) else { return }
        await sleepCancellable(seconds: min(max(0, waitSeconds), 30))
    }

    /// Quit Find My if it is running. Safe to call when nothing is open.
    static func terminateIfRunning(logger: LogStore) async {
        await terminateAsync(logger: logger)
    }

    static func isRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    @discardableResult
    private static func terminate(logger: LogStore) -> Int {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        var terminated = 0
        for a in apps {
            if a.terminate() { terminated += 1 }
            if !a.isTerminated { a.forceTerminate() }
        }
        if !apps.isEmpty {
            logger.info("Find My terminated (\(apps.count))")
        }
        return terminated
    }

    private static func terminateAsync(logger: LogStore) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .utility).async {
                _ = terminate(logger: logger)
                cont.resume()
            }
        }
    }

    private static func openApplicationAsync(at url: URL) async throws -> NSRunningApplication {
        let config = NSWorkspace.OpenConfiguration()
        config.hides = true
        config.activates = false
        return try await withCheckedThrowingContinuation { cont in
            NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                if let error { cont.resume(throwing: error); return }
                // If the returned app is nil, we still proceed (we only need the side-effect of launch).
                cont.resume(returning: app ?? NSRunningApplication())
            }
        }
    }

    private static func sleepCancellable(seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        do {
            try await Task.sleep(for: .seconds(seconds))
        } catch {
            // Cancelled sleeps proceed to the next step (terminate / relaunch).
        }
    }
}
