## 1. Templates and picker

- [x] Implement local library, shortcut settings and transactional persistence.
- [x] Add searchable native picker, keyboard navigation and copy fallback.
- [x] Validate focused destination and send only a paste action where supported.

## 2. Verification

- [x] Exercise the isolated native flow and catch a wrong-target mutation.
- [x] Run OpenSpec, local quality, native regression and package checks.

## 3. Local feedback

- [x] Add main-window entry and distinguish the panel shortcut from favorite keys.
- [x] Clarify macOS permission refusals and handle native click and Return consistently.
- [x] Reproduce the transient focus failure on build 24 and verify build 25.

## 4. Shortcut and permissions feedback

- [x] Add independently recorded panel, direct paste and picker shortcuts with legacy favorite compatibility.
- [x] Add a draggable authorization helper for the running bundle.
- [x] Verify dispatch, native settings, quality, regression and the universal build 26 package.

## 5. Picker placement and modifier shortcuts

- [x] Toggle the panel with its shortcut and wrap the full preview.
- [x] Anchor the picker beside the field and fall back near the pointer.
- [x] Record modifier-only panel shortcuts and hide permission controls when granted.
- [x] Verify and switch the local application and Dock pin to build 27.
