# How to update your fleet repo to a new fleet template

*How-to: take the template's changes, including ones that change the repo's files, and deploy them.*

The fleet repo pins this template as its `fleet` input. When `fleet` starts and the template
has moved on upstream, it says so on one line. To take the changes:

```bash
fleet update
```

It runs three steps, each in the sandbox:

1. `nix flake update fleet`: the new template (and the nixpkgs it brings).
2. The new template's `migrate`: it changes the repo's files to the format the new template
   reads, then checks that the repo evaluates (`nix flake check --no-build`).
3. It asks whether to deploy, and runs `fleet deploy` if you say yes.

Nothing is committed. Review the changes before you deploy or commit:
```bash
git diff --staged        # or: jj diff
```

## When `fleet` itself fails

A repo in a format its template no longer reads does not evaluate, so its own `fleet` and
`nix develop` stop with a message that names the command to run. These two run without
evaluating the repo:

```bash
nix run --inputs-from . fleet -- migrate    # the migrations of the template flake.lock pins
nix run github:rezarajan/nixos-fleet-starter -- update   # or: the latest template, then migrate
```

If the message says the repo is newer than its template, a colleague migrated it to a newer
template than your `flake.lock` pins: run `update`.

## A repo from before `fleet migrate` (site.nix and hosts.nix)

Run this once in the repo:
```bash
nix run github:rezarajan/nixos-fleet-starter -- update
```
Its `flake.lock` pins a template with no `update`, so start it from upstream. The migration
turns `site.nix` and `hosts.nix` into `site.json` and `hosts.json`, and makes `flake.nix`
`fleet.lib.mkFleet { root = ./.; }`. Their comments are not carried over. The migration
stops, and changes nothing, if:

- **An entry is code, not plain data** (a function, a path such as `imports = [ ./x.nix ]`,
  or `lib.mkForce`). Move that machine's settings to `hosts/<name>/default.nix`, a NixOS
  module (a directory with one is a machine by itself), remove the entry, and run it again.
- **`flake.nix` passes mkFleet something else** (another `secretsFile`, say). Make the call
  `fleet.lib.mkFleet { root = ./.; }`, keeping any `modules` or `systems`, and run it again.

It also removes a `.sops.yaml` written by the old `fleet sync`: sops now gets its config from
Nix.

## What a migration is

Each change to the repo's files comes with a migration, `migrations/NNN-name.sh` in this
repo, and `site.json`'s `version` says which have run. See [Your fleet repo: format and
migrations](../reference/fleet-repo.md#format-and-migrations).
