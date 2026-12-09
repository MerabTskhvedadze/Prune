# Known fixes

## Accessibility is on in System Settings, but Prune reads no text after a rebuild

- Cause: the default build signs ad hoc. macOS can treat the new binary as a different app, so the old permission does not apply to it.
- Fix: run `./Scripts/run.sh --reset-tcc`, then turn Prune on again in System Settings, Privacy & Security, Accessibility. To keep the permission across builds, set `PRUNE_SIGN_IDENTITY` to an Apple Development identity before the build.
- Found: recorded in `README.md` at commit `f2a583c`, 2026-12-08. No agent reproduced it.
