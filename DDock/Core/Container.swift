/// Composition root: constructed once in `AppDelegate`, injected explicitly. No `.shared`.
struct Container {
    let ddev: DDEV
    let toolchain: Toolchain
    /// Not part of `toolchain` - see `Cloudflared`'s doc comment.
    let cloudflared: Cloudflared

    /// Each tool builds its own resolver via `.live()` - `ddev`'s instance is also given to
    /// `Toolchain` so both agree on its cached path.
    init() {
        ddev = .live()
        toolchain = Toolchain(ddev: ddev, docker: .live(), homebrew: .live())
        cloudflared = .live()
    }
}
