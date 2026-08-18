/// The result of contacting a provider's servers to confirm a saved credential works - distinct
/// from `Ngrok.isConfigured()`/`Cloudflared.isConfigured()`, which only confirm a value is
/// present locally.
enum CredentialCheck: Sendable, Equatable {
    case valid
    case invalid(message: String)
}
