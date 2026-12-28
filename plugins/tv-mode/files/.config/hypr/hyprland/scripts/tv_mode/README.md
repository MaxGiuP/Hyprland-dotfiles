# TV Home

Native TV launcher for this Hyprland setup: a Rust backend and a Qt Quick/QML
interface hosted by a separate Quickshell process. Steam is one app on the home
screen. Video services use the existing Chrome TV profile and its sign-ins.
This does not implement a streaming service client or replace service DRM.

## Install and open

```sh
~/.config/hypr/hyprland/scripts/tv_mode/install-home.sh
~/.config/hypr/hyprland/scripts/tv_mode/start.sh
```

The existing **Super+Shift+G** shortcut opens TV Home. The backend starts on
demand through `tv-home.service`. It requires the TV output (`HDMI-A-2`, with
legacy connector-name fallbacks); it never substitutes a desk monitor.

Use arrows and Enter/OK, a controller, or the phone trackpad. The phone remote
now has Home and a directional pad. Home keeps the current app running, Resume
returns to it, and Close closes the foreground TV app and returns home. Desktop
hides TV mode without terminating games or browsers. Unplugging the TV hides the
home screen and preserves apps; reconnect it and use the shortcut to resume.

**Phone remote** in the header opens the existing authenticated remote and sends
its link through the already-paired KDE Connect device. The phone and PC must
be able to reach each other on the network. If the remote is already open when
upgrading, restart that remote server and refresh its page to get the new buttons.
The existing volume, audio-output picker, keyboard and scrolling remain available.
Use the output picker to select the TV audio output.

## App catalog

Edit `apps.json` in this directory and restart `tv-home.service`. Every entry
has a unique `id`, display metadata, an argument array (`command`), and a regular
expression matching its Hyprland window class (`match`). `~/` is expanded in
arguments. Commands are executed directly, without shell parsing. Match specific
classes to avoid moving unrelated desktop windows. The UI supports four columns
and eight apps per page, navigating to further pages with the directional pad.

## Components and commands

- `../../rust/desktop-bridge/src/bin/tv_home.rs`: session lifecycle, catalog,
  navigation, app launch/resume, window routing and TV pointer confinement.
- `~/.config/quickshell/tv-home/`: native TV interface, independent of the main
  desktop shell. A private Unix socket provides state updates and commands.
- `tv-phone-remote`: existing token-authenticated phone web remote, with a
  direct socket adapter to the native backend. No new network server is added.
- `tv-mode-daemon`: retains controller support, yields routing to TV Home while
  its session is active, and sends home-screen controller input to the backend.

```sh
tv-home status
tv-home home
tv-home launch youtube
tv-home resume
tv-home close
tv-home stop
journalctl --user -u tv-home.service
```

The socket lives at `$XDG_RUNTIME_DIR/tv-home/control.sock`, in a mode-0700
directory, with mode-0600 access. It accepts bounded newline-delimited JSON:
`{"method":"key","key":"right"}`. `watch` subscribes to state updates. The
remote can launch only catalog app IDs; it cannot submit executable commands.
Runtime state, remote tokens, generated binaries, and Chrome data are not tracked.

For manual integration testing, `TV_HOME_TEST=1` uses a separate socket and
window title; `TV_HOME_MONITOR` and `TV_HOME_CATALOG` can target a temporary
virtual output and a test-only app catalog. Tests disable phone link sharing.

## Validation

```sh
cargo test --locked --manifest-path ~/.config/hypr/hyprland/rust/desktop-bridge/Cargo.toml
python3 -m unittest discover -s ~/.config/hypr/hyprland/scripts/tv_mode/tests
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml ~/.config/quickshell/tv-home/*.qml
```

The TV UI is native; streaming sites still use browser controls. Directional
navigation in websites depends on the site, so the phone trackpad and keyboard
remain available. Hardware playback, HDMI audio and a physical controller need
a check with the actual TV attached.
