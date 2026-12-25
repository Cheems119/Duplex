# Contributing

Use the [build guide](docs/BUILD.md) to set up a checkout. Start with a small change and explain which platform and screen it affects. For UI changes include a screenshot with sample data. Please keep English and Simplified Chinese strings in sync.

- Run `dart analyze` and `flutter test --no-pub` in `app/` after restoring packages.
- Run `cargo test --workspace --locked` in `rust/` for core changes. Tests marked ignored need a local engine and dedicated ports.
- Keep the Dart and Rust sides of a bridge change together, including generated bindings. Rebuild the native libraries after changing the worker or bridge.
- Label results as fixture replay, loopback or real LAN measurements. Keep sample timing and missing intervals intact.
- Redact hostnames, addresses, notes, serials, local paths and credentials from reports. Only test on networks and devices you have permission to use.

For a bug report, include app and OS versions, direction, protocol, steps to reproduce, expected behavior and what happened. Avoid posting sensitive security details in a public issue. Contributions should be your own work or come with clear redistribution rights and attribution.
