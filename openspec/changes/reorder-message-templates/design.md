## Context

The AppKit settings table and picker both use the same catalog search. The catalog currently sorts by fixed favorite slot, picker key presence, title and ID. IDs already own shortcuts and persist in a local JSON array.

## Decisions

- Use the existing array as the order after the first actual move. An optional marker distinguishes libraries that still use the original display order. Materialize that display order on the first successful move. This adds one optional field to the existing document.
- Use the settings table's native local row dragging and two accessible move buttons. Both submit a template ID and insertion position through one move path. Keep selection on the moved template and scroll it into view after persistence.
- Save the new order through the controller's existing atomic catalog write. Only refresh settings after success. Follow the settings editor's current save-or-reset rule when it contains a draft.
- Use the catalog for both unfiltered and filtered picker results. Use configured picker keys and direct-insertion keys as stored on the templates.

## Verification

Run the existing native template fixture on the base, then add scenarios for legacy order, moves in both directions, boundary and invalid drops, draft preservation, failed write and retry, fresh catalog load, search and shortcuts. Inspect the settings and picker under both system appearances. Run the required quality, native regression and universal DMG checks.
