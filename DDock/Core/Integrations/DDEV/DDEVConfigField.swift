import Foundation

/// A Project Config field whose valid values are enumerable and sourced from `ddev`'s own
/// shell-completion introspection command rather than mirrored from docs or a network source
/// (ADR-0014, "Completion-sourced values" in `CONTEXT.md`).
enum DDEVConfigField: String, CaseIterable, Sendable {
    case projectType = "project-type"
    case phpVersion = "php-version"
    case database
    case nodejsVersion = "nodejs-version"
    case composerVersion = "composer-version"

    /// Used only if `ddev __complete config --<flag>=` errors or returns something unparseable -
    /// captured live against the installed ddev v1.25.2 during ADR-0014's investigation. Kept
    /// deliberately small since this is a fallback, never the primary source of truth.
    var fallbackValues: [String] {
        switch self {
        case .projectType:
            [
                "asterios", "backdrop", "cakephp", "codeigniter", "craftcms", "drupal", "drupal6", "drupal7",
                "drupal8", "drupal9", "drupal10", "drupal11", "drupal12", "generic", "joomla", "laravel",
                "magento", "magento2", "php", "shopware6", "silverstripe", "symfony", "typo3", "wordpress", "wp-bedrock",
            ]
        case .phpVersion:
            ["5.6", "7.0", "7.1", "7.2", "7.3", "7.4", "8.0", "8.1", "8.2", "8.3", "8.4", "8.5"]
        case .database:
            [
                "mariadb:10.1", "mariadb:10.2", "mariadb:10.3", "mariadb:10.4", "mariadb:10.5", "mariadb:10.6",
                "mariadb:10.7", "mariadb:10.8", "mariadb:10.11", "mariadb:11.4", "mariadb:11.8",
                "mysql:5.7", "mysql:8.0", "mysql:8.4",
                "postgres:9", "postgres:10", "postgres:11", "postgres:12", "postgres:13",
                "postgres:14", "postgres:15", "postgres:16", "postgres:17", "postgres:18",
            ]
        case .nodejsVersion:
            ["24", "auto", "engine"]
        case .composerVersion:
            ["2", "2.2", "stable", "preview", "snapshot"]
        }
    }

    /// Whether the completion-sourced list is the full valid set (safe for a plain, closed
    /// `Picker`) or only curated hints alongside DDEV's own "or any version" allowance, which needs
    /// a control that still accepts free text (ADR-0014).
    var isClosedEnum: Bool {
        switch self {
        case .projectType, .phpVersion, .database: true
        case .nodejsVersion, .composerVersion: false
        }
    }

    /// A human-readable label for one `database` completion value (`"mariadb:10.6"` ->
    /// `"MariaDB 10.6"`) - the other fields' raw values are already display-ready.
    static func displayLabel(for databaseValue: String) -> String {
        let parts = databaseValue.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return databaseValue }
        return "\(engineDisplayName(String(parts[0]))) \(parts[1])"
    }

    /// The engine half of `displayLabel(for:)`, exposed separately for the engine-then-version
    /// Database picker.
    static func engineDisplayName(_ engine: String) -> String {
        switch engine {
        case "mariadb": "MariaDB"
        case "mysql": "MySQL"
        case "postgres": "PostgreSQL"
        default: engine
        }
    }
}
