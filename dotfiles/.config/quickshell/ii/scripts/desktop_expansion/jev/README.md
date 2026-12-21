# Jev task decisions

Rust helper for the left sidebar Tasks page. This is a typed decision service,
not a chat provider; the existing assistant is unchanged.

Build and install: `sh build.sh` (Rust/Cargo required at build time only).
The binary is installed at `~/.local/libexec/ii/ii-jev`.

Store the TypeSafe key locally at
`$XDG_CONFIG_HOME/illogical-impulse/credentials/typesafe.key` (default `~/.config`),
owned by the current user, mode 0600. Never commit it. The local status probe
reads permissions and key shape without contacting the network.

Use: Left sidebar → Tasks → enter a draft → Jev Check. The button explicitly
sends only that draft to https://api.typesafe.ai/v1/systemone. There is no polling,
background upload, history scanning, auto-execution or automatic task mutation.
The two Choice questions request a suggested next action and explicit urgency;
confidence is displayed and uncertain results invite review.

Settings → Sidebar widgets → Optional task decisions disables the tool and
cancels local in-flight work. Cancellation cannot recall data already sent.
Known key-shaped input is rejected as a convenience, not a confidentiality
guarantee; do not submit secrets or confidential work/customer data.

Limits: 2000 Unicode characters, bounded stdin/response, 15-second network
request timeout, HTTPS-only official endpoint, redirects disabled, sanitized
errors. Credentials and text are never command-line arguments or log output.
No Python production dependency; Python is used by Qt/CLI regression fixtures.

Tests: `cargo test --locked`; `cargo clippy --all-targets -- -D warnings`.
Compile debug binary for `tests/jev_cli_test.py`; run `tests/jev_runtime_test.py`
and `tests/jev_card_test.py` from the shell source root. Fixture decisions are
explicitly fake and do not constitute live API evidence.

Official contract: https://docs.typesafe.ai/introduction/quickstart
