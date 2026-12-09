## Context

NoSleep is a native macOS 14+ app with a status menu and a standard application menu. Its power actions have their own permissions and lifecycle.

## Decisions

- The settings window records the global panel shortcut and two optional shortcuts per template. The direct shortcut is global. The picker shortcut is handled in the nonactivating panel, and keys used to type or navigate in search require list focus.
- Carbon registers global shortcuts that include a regular key. Modifier-only panel shortcuts use AppKit event monitors while configured. The monitors check Accessibility and secure input, pass events through and use regular key presses only to cancel a pending modifier gesture. Registration and persistence are transactional so a rejected edit keeps the previous bindings.
- Capture the frontmost process and focused editable element through read-only Accessibility APIs before opening the panel. Require the same target when inserting. Perform a single process-targeted paste when the previous clipboard can be preserved. Explicit copy is independent of insertion authorization.
- Persist user data atomically under Application Support and outside the diagnostic export allowlist.
- Route the main window's Templates button to settings. Check Accessibility and paste-event authorization independently. The explicit permission action opens the macOS Accessibility list and presents a drag source carrying the running app bundle's file URL.
- After either insertion control closes the picker, retry only while the original application can regain focus and no different field has been reported.
- Place the picker near the caret or field returned by Accessibility and keep it inside that display's visible frame. Use the pointer when the editor does not expose usable coordinates. The preview wraps and scrolls.

## Risks

Accessibility support varies by app. Unknown focus, secure input and known terminal targets use explicit copy. Clipboard restoration is conditional on ownership. Native permission grants and third-party composer acceptance require a manual check.
