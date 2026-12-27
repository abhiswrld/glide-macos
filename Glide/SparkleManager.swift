import Foundation
import Sparkle

@MainActor
final class SparkleManager: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    static let shared = SparkleManager()

    @Published private(set) var availableUpdateVersion: String?
    private(set) var updaterController: SPUStandardUpdaterController!

    private override init() {
        super.init()
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
    }

    func checkForUpdates() {
        updaterController.checkForUpdates(nil)
    }

    // MARK: - SPUStandardUserDriverDelegate (Gentle Reminders)

    var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        true
    }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        availableUpdateVersion = version

        if !state.userInitiated {
            NotificationManager.shared.sendNotification(
                title: "Glide \(version) Available",
                body: "Open Glide and click Check for Updates to install.",
                identifier: "sparkleUpdate_\(update.versionString)"
            )
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        availableUpdateVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableUpdateVersion = nil
    }
}
