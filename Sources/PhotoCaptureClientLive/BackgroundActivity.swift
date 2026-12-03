#if os(iOS)
    import UIKit

    /// Asks iOS to keep the app running after it leaves the foreground until `end()`, so a movie still being
    /// finalized is not cut off. Ends itself if iOS runs out of patience first.
    @MainActor
    final class BackgroundActivity {
        private var identifier = UIBackgroundTaskIdentifier.invalid

        init(name: String) {
            identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                self?.end()
            }
        }

        func end() {
            guard identifier != .invalid else { return }
            UIApplication.shared.endBackgroundTask(identifier)
            identifier = .invalid
        }
    }
#endif
