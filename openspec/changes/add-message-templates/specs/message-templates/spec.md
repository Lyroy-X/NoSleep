## ADDED Requirements

### Requirement: Local template library and shortcut

NoSleep SHALL provide named multiline messages, one optional global panel shortcut, and independent optional global direct-insertion and picker-only shortcuts per message. It SHALL preserve previously configured favorite keys. Settings SHALL persist locally without exporting template contents in diagnostics.

#### Scenario: Organize a library and reopen it

- **WHEN** a user saves a message and configures supported shortcut keys for both contexts
- **THEN** the template and its shortcuts SHALL be available after reopening the app

#### Scenario: Shortcut or save is rejected

- **WHEN** a shortcut is unavailable or a library write fails
- **THEN** an error SHALL be shown and the previously working settings SHALL remain available

#### Scenario: Open settings and distinguish shortcut scopes

- **WHEN** the user opens template settings from the main window
- **THEN** the panel-opening shortcut and each template's direct and picker-only keys SHALL be shown as separate controls

#### Scenario: Record a panel shortcut made of modifiers

- **WHEN** a user records two or more modifier keys together and releases them without pressing another key
- **THEN** settings SHALL save that chord and apply it on release, subject to Accessibility authorization

### Requirement: Searchable picker

NoSleep SHALL show all templates in a searchable panel from the configured shortcut or its status menu. It SHALL support keyboard selection and picker-only shortcuts.

#### Scenario: Find and select a message

- **WHEN** the user types a query that matches a title or text
- **THEN** the picker SHALL show the matches and allow selecting an entry with arrows and Return

#### Scenario: Toggle the picker beside the focused editor

- **WHEN** a user presses the global panel shortcut
- **THEN** the picker SHALL open next to the caret or input field if known, fall back to the pointer, and stay within the visible display
- **AND** pressing the same shortcut again SHALL dismiss the picker without inserting text

#### Scenario: Read a long template

- **WHEN** the user highlights a template with long lines
- **THEN** the picker SHALL wrap the full preview and make overflowing content scrollable

#### Scenario: Choose a template by its picker key

- **WHEN** the user presses a configured picker key inside the picker
- **THEN** the matching template SHALL be selected for insertion, with unmodified typing preserved while search has focus

#### Scenario: Insert without opening the picker

- **WHEN** the user presses a registered direct-insertion shortcut with an eligible original field
- **THEN** NoSleep SHALL attempt to insert the assigned message without showing the picker on success

### Requirement: Confirm destination without sending

NoSleep SHALL require the original focused editable target to remain eligible before attempting automatic insertion. It SHALL insert plain text without issuing an Enter or Send command. It SHALL offer explicit copy independently of Accessibility authorization and avoid overwriting newer clipboard contents during restoration.

#### Scenario: Insert multiline text in the original field

- **WHEN** the user selects a template and the original editable target is still confirmed
- **THEN** the app SHALL attempt to insert the exact text at the current selection in that field without sending the message

#### Scenario: Target or permission is lost

- **WHEN** the original field is unavailable, has changed, is protected or lacks the required system permission
- **THEN** the app SHALL refuse automatic insertion and make explicit copying available

#### Scenario: Return and the Insert button reacquire the original field

- **WHEN** the original app temporarily reports no focused field as the picker closes
- **THEN** both entry points SHALL wait briefly for the exact original field and refuse insertion if another field or app takes focus

#### Scenario: Only one system authorization is granted

- **WHEN** macOS trusts Accessibility queries but refuses posting the paste event
- **THEN** settings and the picker SHALL identify the missing paste permission and keep explicit copying available

#### Scenario: Grant access to the running copy

- **WHEN** the user opens macOS permissions from NoSleep without Accessibility access
- **THEN** the app SHALL show a draggable icon carrying the currently running bundle URL and open System Settings

#### Scenario: Permission has been granted or revoked

- **WHEN** both insertion permissions are available
- **THEN** the system permission buttons SHALL be hidden
- **AND** when either permission is unavailable the buttons SHALL return when the settings window is opened or refocused

#### Scenario: Pasteboard changes before restoration

- **WHEN** a later copy occurs after NoSleep prepared a paste
- **THEN** NoSleep SHALL preserve the newer clipboard content
