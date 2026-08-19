/// Composition root: constructed once in `AppDelegate`, injected explicitly rather than through a
/// `.shared` singleton.
struct Container {
    let ddev: DDEV
    let toolchain: Toolchain
    /// Not part of `toolchain` - see `ShareProviderAvailability`'s doc comment.
    let shareProviderAvailability: ShareProviderAvailability

    /// Each tool builds its own resolver via `.live()` - `ddev`'s instance is also given to
    /// `Toolchain` so both agree on its cached path; `homebrew`'s instance is shared the same way
    /// with `shareProviderAvailability`.
    init() {
        ddev = .live()
        let homebrew = Homebrew.live()
        toolchain = Toolchain(ddev: ddev, docker: .live(), homebrew: homebrew)
        shareProviderAvailability = ShareProviderAvailability(ngrok: .live(), cloudflared: .live(), homebrew: homebrew)
    }
}
