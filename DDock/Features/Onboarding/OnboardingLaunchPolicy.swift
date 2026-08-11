import Foundation

/// Governs only the automatic launch-time trigger; Settings' manual button bypasses this entirely.
enum OnboardingLaunchPolicy {
    /// Kept as its pre-rename literal ("OnboardingDisposition") deliberately - changing it would
    /// re-show the wizard once to every existing install on upgrade.
    private static let hasCompletedOnboardingDefaultsKey = "OnboardingDisposition.hasCompletedOnboarding"

    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: hasCompletedOnboardingDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasCompletedOnboardingDefaultsKey) }
    }

    /// Marks onboarding completed even when the wizard isn't shown - a clean check still counts.
    static func shouldShowWizard(container: Container) async -> Bool {
        defer { hasCompletedOnboarding = true }

        guard !hasCompletedOnboarding else { return false }

        let statuses = await container.toolchain.checkAll()
        return [statuses.ddev, statuses.homebrew, statuses.docker].contains { $0 != .ready }
    }
}
