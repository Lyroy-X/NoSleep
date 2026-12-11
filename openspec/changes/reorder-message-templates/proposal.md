# Proposal

## Why

Users need to put frequently inserted messages in an order they can remember. The settings list and picker currently compute their order from shortcuts and template titles.

## What Changes

- Allow dragging saved templates in settings and moving the selected template up or down with accessible buttons.
- Save the order immediately and use it in the picker, including filtered results.
- Keep the existing display order until the first move and preserve configured shortcuts.

## Capabilities

### New Capabilities

- `message-templates` gains manual ordering for the existing local catalog.

### Modified Capabilities

The existing template contract is in the `add-message-templates` change. This delta adds ordering requirements under the same capability.

## Impact

The AppKit settings table, template catalog and controller share the ordering change. The picker uses the catalog's existing search path.
