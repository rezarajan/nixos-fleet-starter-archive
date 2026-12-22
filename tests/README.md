# Migration fixtures

`formats/<version>-<name>/` is a fleet repo in a past format; `formats/current/` is the same
fleet in the current format (its `flake.nix` is `template/flake.nix`). The `migrations` check
migrates each past one and compares it with `current`; the `migrated` check evaluates `current`.

When a migration is added: copy `current/` (with the template's `flake.nix`) to
`formats/<old version>-<name>/`, then bring `current/` to the new format.
