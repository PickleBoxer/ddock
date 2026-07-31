import Foundation

/// Decides whether the onboarding wizard should auto-show at launch - the DDock-scaled
/// equivalent of phpmon's `Toolchain.onboardingDisposition()`. Only ever governs the *automatic*
/// launch-time trigger; the manual "run onboarding again" button in Settings bypasses this
/// entirely and shows the wizard unconditionally, regardless of `hasCompletedOnboarding` or
/// current tool status.
enum OnboardingDisposition {
    private static let hasCompletedOnboardingDefaultsKey = "OnboardingDisposition.hasCompletedOnboarding"

    /// One source of truth for the persisted flag - never auto-resets; only cleared by deleting
    /// the app's `UserDefaults` domain or reinstalling.
    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: hasCompletedOnboardingDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasCompletedOnboardingDefaultsKey) }
    }

    /// Checks all three services concurrently - independent `Process` calls, nothing to race on -
    /// then marks onboarding as completed for every future launch, whether or not the wizard is
    /// actually shown this time (a clean first-launch check is still a completed first launch).
    static func shouldShowWizard(container: Container) async -> Bool {
        defer { hasCompletedOnboarding = true }

        guard !hasCompletedOnboarding else { return false }

        async let ddevStatus = container.toolchain.status(.ddev)
        async let homebrewStatus = container.toolchain.status(.homebrew)
        async let dockerStatus = container.toolchain.status(.docker)

        let statuses = await [ddevStatus, homebrewStatus, dockerStatus]
        return statuses.contains { $0 != .ready }
    }
}
