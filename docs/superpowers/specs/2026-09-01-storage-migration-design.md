# Storage Migration Design

## Goal

Allow users to move existing stickies to a newly selected storage folder without risking partial copies or silent data loss.

## Scope

This first pass implements safe copy-and-switch migration. It copies `db.json`, `notes/`, and optional `assets/` to the target folder, validates the staged result, commits it into the target, and only then updates the storage bookmark. The original storage folder is retained.

## Behavior

When the user chooses a new storage folder, Settings offers:

- `Move Existing Stickies`: copy current storage to the selected folder, validate, then switch storage.
- `Use This Folder Only`: switch to the selected folder without moving current data.
- `Cancel`: leave settings unchanged.

Migration fails without changing the active storage if:

- The target already contains `db.json`, `notes/`, or `assets/`.
- The staged database cannot be decoded.
- A note listed in `db.json` has no matching `notes/<uuid>.md`.
- Any copy, validation, or commit step throws.

## Architecture

`StorageMigrator` performs filesystem work using a hidden staging directory under the selected target. `SettingsActions.moveStorage` calls the migrator and saves the bookmark only after migration succeeds. `SettingsView` remains UI-only and displays success/failure alerts.

## Testing

Unit tests cover successful migration, source retention, asset copying, validation failure, and refusal to overwrite existing target storage. Manual tests cover all three Settings choices and restart behavior.
