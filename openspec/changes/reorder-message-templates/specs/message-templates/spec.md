## Purpose

Let users choose the order of the stored templates they see when inserting messages.

## ADDED Requirements

### Requirement: Manual template order

NoSleep SHALL let the user reorder saved templates in settings by dragging rows or using accessible move controls. It SHALL use the saved order for the full picker list and preserve the relative order of search matches. Moving an item SHALL preserve its content and shortcuts.

#### Scenario: Open a library without a manual order

- **WHEN** a user opens an existing catalog that has never been reordered
- **THEN** settings and the picker SHALL show the same starting order as before the update

#### Scenario: Move a saved template and reopen the picker

- **WHEN** a user moves a saved template to a new position, including across entries with favorite keys
- **THEN** settings SHALL show the new order and the moved row SHALL remain selected
- **AND** the picker SHALL use that order when reopened and when searching
- **AND** the order and shortcut assignments SHALL survive restarting NoSleep

#### Scenario: Edit the library after reordering

- **WHEN** a user saves a new template, edits a template or deletes a template after setting a manual order
- **THEN** a new template SHALL appear at the end and existing templates SHALL keep their relative order

#### Scenario: A move cannot be saved

- **WHEN** a user attempts to reorder while the editor has unsaved changes or the library write fails
- **THEN** settings SHALL explain the refusal, keep the current order and preserve any draft
- **AND** the move SHALL be possible after the cause is resolved

#### Scenario: A move has no destination

- **WHEN** the current list is empty or the selected template is already at the boundary for a move
- **THEN** the unavailable move control SHALL be disabled
- **AND** a drop that leaves the order identical SHALL leave the library intact
