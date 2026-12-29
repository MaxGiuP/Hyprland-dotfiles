# Desktop bridge

Native helper binaries for this Hyprland setup:

- `tv-mode-daemon` combines TV window routing and Xbox controller shortcuts in
  one process.
- `tv-home` provides the TV Home backend.

Build and install:

```sh
cargo build --release --locked
install -Dm755 target/release/tv-mode-daemon "$HOME/.local/bin/tv-mode-daemon"
install -Dm755 target/release/tv-home "$HOME/.local/bin/tv-home"
systemctl --user daemon-reload
systemctl --user disable --now tv-controller-toggle.service tv-stack-listener.service
systemctl --user enable --now tv-mode-daemon.service
```

Useful checks:

```sh
tv-mode-daemon --check
```
