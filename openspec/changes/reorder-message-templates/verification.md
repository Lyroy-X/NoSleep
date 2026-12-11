# Verification — manual template order

Scope is NoSleep 4.4.0 build 28, based on main `62f53652d5380f27d557512421556586a7f4f31d`. Checks ran on macOS 27.0.1 arm64 with Apple Swift 6.4 and Python 3.12.14.

| Scenario | Check | Result |
| --- | --- | --- |
| Legacy library opens in its original order | Baseline order probe and isolated AppKit fixture with saved favorites | Passed |
| Buttons and drag move the row through the library | AppKit button actions and drag source/drop callbacks, both boundaries, selection and no-op drop | Passed |
| The picker follows the order after reopening and during search | Controller reads the persisted catalog, filters results, and inserts the first match into a fake target | Passed |
| Shortcuts and order survive edits | Favorite and direct keys still insert the original text. Add, rename and delete preserve the remaining order | Passed |
| Save failure and retry preserve state | Draft refusal and a private filesystem write failure, then successful retry | Passed |

## Checks

- `python3 tests/message_templates_acceptance.py` passed. The fixture saved settings in light and dark appearances and caught both existing insertion safety mutants.
- `./scripts/test.sh --local` passed the full local regression, including app UI, startup, lifecycle and the diagnostics budget.
- Both quality commands in `docs/quality-gates.md` passed with the exact base SHA above, pinned actionlint 1.7.12 and the native proof lane.
- The Taskflow-bundled OpenSpec 1.14.1 strict validator accepts `reorder-message-templates`.
- `./scripts/package-dmg.sh` and `python3 tests/dmg_acceptance.py build/NoSleep-universal.dmg` passed. The read-only mount verified the layout in Finder, signature, build and exact binary for both architectures.

Manual pointer gestures, VoiceOver and insertion into external apps were outside the isolated fixture. Running on Intel, hosted CI, real power, first administrative setup, shutdown/restart, physical lid closure and downloaded-app Gatekeeper still require separate acceptance.
