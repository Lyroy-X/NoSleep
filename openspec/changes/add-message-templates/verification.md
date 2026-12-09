# Verification — message templates

Scope: NoSleep from main 8321c70559652196f2dd65bc2546b57706fac920, version 4.3.0, feature/message-templates. Local native runs used macOS 27.0.1 on Apple Silicon.

| Requirement | Implementation | Check | Result |
| --- | --- | --- | --- |
| Local library and independent shortcuts | MessageTemplates, MessageTemplateSettings, TemplateShortcutBinding | Native settings round trip, legacy favorite migration, exact text, corrupt file and save refusal, conflicts and retry | Passed |
| Search and keyboard selection | MessageTemplatePicker and MenuApp menu entries | Native selected row, search, picker-specific bindings, actual menu routing and screenshots in both appearances | Passed |
| Collision between processes | TemplateGlobalHotKeys | Two isolated processes exercise register, conflict and release, then a fresh process retries | Passed |
| Target checking and copy fallback | TemplatePasteGate and SystemTemplateInsertion | Isolated native focus and exact multiline insertion, focus mutation, explicit copy, authorization refusal and retry | Passed |
| Paste without a send command | TemplatePasteKeystroke | Exact Command-V down/up, Return mutation rejected, built-binary Accessibility and input symbol allowlist | Passed |
| Clipboard restoration | TemplateClipboard | Unique private pasteboard with multiple representations, concealed data refusal, newer copy wins and empty baseline | Passed |

OpenSpec strict validation, the local quality gate, native regression proofs, the complete native local suite, the separate compact-status mutation and the universal DMG acceptance all passed. DMG acceptance inspected the application signature, exact bundle/version and arm64/x86_64 slices. The native run used fake power dependencies and did not install the application or grant Accessibility permission.

Manual acceptance remains open for Codex Desktop and Chrome with real macOS Accessibility permission, execution on Intel, first administrative setup, real power, shutdown/restart, physical lid closure and downloaded-app Gatekeeper.

The user chose the searchable mini-panel and requested configurable shortcuts and insertion into the original field without sending.

## Local feedback on build 24

| Scenario | Result in build 25 |
| --- | --- |
| Access template settings from the main window | Native toolbar button routes to the same settings action as the menu |
| Record a global shortcut separately from the favorite key | Native fixture clicks the recorder, sends the chord through the settings window and reopens the saved catalog |
| Click Insert when the original field disappears briefly | The same scenario built and failed against build 24. Build 25 waits for the original field and passes. A different field or app remains a refusal |
| Press Return in the picker | The native window key path inserts once. A mutation that substitutes Return for Command-V fails |
| Accessibility is allowed but paste events are denied | The UI reports the distinct permission failure. Explicit copying remains available |

All final local checks ran against build 25. The signed universal DMG was accepted and the previously running build 24 was left active. The live permission and paste path in the user's external editors still requires granting access to the exact build and trying those editors.

## Local feedback on build 25

| Scenario | Check in build 26 |
| --- | --- |
| Edit the panel, direct and picker bindings independently | Actual settings-window typing records a function key, a modified chord and an unmodified punctuation key. The isolated suite checks persistence, migration, collisions, cancellation and retention of the previous registration on failure. |
| Open the picker with the saved global shortcut | The native dispatcher test failed with the earlier handler and passes with both keyboard event phases registered on the dispatcher. It checks that a repeated press cannot run the action and an unrelated event is unhandled. The controller fixture checks that the panel action opens the picker. |
| Insert directly and use a key inside the picker | The native fixture checks direct insertion with the picker closed, copy fallback after refusal and unmodified picker keys in the list while keeping search input usable. |
| Grant access to the running app bundle | The helper displays the branded app icon and writes the exact bundle file URL to an isolated pasteboard. Dragging into System Settings and granting permission are manual acceptance. |

OpenSpec strict validation, the local quality gate, native regression proofs, the complete local native suite, the separate compact-status mutation and the signed universal DMG acceptance passed for build 26. Build 25 remained active. System permissions and live insertion into external editors were not changed or verified for build 26.

## Local feedback on build 26

| Scenario | Check in build 27 |
| --- | --- |
| Permission controls only appear when needed | Native settings checks both authorization changes and control visibility with fake system permissions. |
| Record and use Option–Command by itself | The native settings window records real AppKit flags-change events, reloads the stored chord and exercises its toggle action. The fixture checks the monitor lifecycle and rejects a single modifier, typing, clicking or changing modifiers during release. |
| Picker tracks the original editor | The native picker uses the provided field position. Geometry tests cover below, above, beside a tall field, and a negatively offset screen. |
| Read the complete preview | The native preview retains the full multiline template, wraps long lines and lays out text beyond the scroll viewport. Existing copy and insert assertions confirm exact text and the original field. |

System-wide physical key delivery and third-party editor caret geometry depend on macOS and the editor. They remain manual acceptance with permission for the active build. Native tests used private data and the fake insertion platform.

OpenSpec strict validation, the local quality gate, native regression proofs, the complete local native suite, the separate compact-status mutation and signed universal DMG acceptance passed. Build 26 exited normally. Build 27 was verified as the only running NoSleep and the sole pinned NoSleep in Dock slot 11. Its live settings reported missing Accessibility permission and displayed both permission buttons.
