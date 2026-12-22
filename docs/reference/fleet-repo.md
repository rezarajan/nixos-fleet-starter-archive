# Your fleet repo: files and settings

*Reference: the layout of a private fleet repo, `site.json`, and the per-machine options.*

## Layout

```
flake.nix            inputs.fleet = the template; outputs = fleet.lib.mkFleet { root = ./.; }
site.json            fleet-wide settings: time zone, locale, admins, access defaults, users; `version`
hosts.json           the inventory: machine name -> its settings (and its `system`, if known)
hosts/<name>/        only what fleet records about a machine (and an optional default.nix)
  facter.json        its hardware report (nixos-facter), recorded by fleet install
  install.json       facts fixed at install time: stateVersion, bootLoader
  identity.json      its public identity (SSH key, age recipient, fleet Tailcat client), recorded by fleet
secrets/fleet.yaml   the fleet seed (random, made once), encrypted to the admins only
secrets/common.yaml  encrypted with sops: Tailscale auth key, password hashes, Wi-Fi passphrases, fallback keys
extra/<name>/        legacy: identity keys from before the fleet seed. Gitignored, optional
```

Nothing secret per machine is stored. Each machine's identity key, Tailcat key (and so its
address) and provisioning SSH key are derived from the seed, the host name and a generation
number. See [Security model](../explanation/security.md#secrets).

## `lib.mkFleet`

```nix
fleet.lib.mkFleet {
  root = ./.;                  # the repo: mkFleet reads site.json, hosts.json, hosts/, secrets/common.yaml
  modules = [ ];               # optional: extra NixOS modules for every machine
  systems = [ "x86_64-linux" "aarch64-linux" ];  # optional: what `nix flake show` lists
}
```

mkFleet decides the file names, so a template change that moves a file never means editing
`flake.nix`. Before it evaluates anything else, it checks `site.json`'s `version` (see
[Format and migrations](#format-and-migrations)) and stops with the command to run if it is
not the one it reads.

The machines are the names in `hosts.json`, plus any directory in `hosts/` that has a
`default.nix`. It returns:

| Output | What it is |
| --- | --- |
| `nixosConfigurations`, `colmenaHive` | Every machine, for `nixos-rebuild` and `colmena` |
| `packages.<system>.<machine>` | The machine's system (`toplevel`), for every architecture in `systems`, or only its own if it declares `system`. Evaluated by `nix flake show`, never built or fetched until used |
| `packages.<system>.installer` | The fleet's kexec installer (x86_64 only) |
| `packages.<system>.installerBoot`, `installerImage` | The installer as a Limine USB image, without any machine's identity. `fleet image` adds that |
| `packages.<system>.fleet`, `set-secret` | The CLI and the secrets helper |
| `apps.<system>.fleet`, `devShells.<system>.default` | `nix run .#fleet`, and the dev shell |
| `fleetMeta` | Read by `fleet`: `hosts`, `sopsAdmins`, `sopsConfig` (sops's config, also given to the dev shell and tools as `SOPS_CONFIG`), `missingIdentities` |

## `site.json` and `hosts.json`

Both are plain data: `fleet set` and friends change them (each setting's valid values are in
[`scripts/settings.txt`](../../scripts/settings.txt)), and so can you, by hand. For what data
cannot say, a machine can also have `hosts/<name>/default.nix`, or `mkFleet` a `modules` list.

`nix flake show` lists every machine under `packages.<system>` for each architecture in
`systems`, and under `nixosConfigurations`. It only evaluates: nothing is built or fetched
from a binary cache. Say which architecture a machine is once you know it (`fleet set`, setting
`system`): it is then listed for that one. Until then `fleet install` and `fleet adopt` check
the real machine (`uname -m`) before changing anything, and stop if it differs.
The fleet installer (`fleet install`, `fleet image`) is x86_64 only; an aarch64 machine joins
with `fleet adopt`.


| Setting | Meaning |
| --- | --- |
| `timeZone` | IANA zone, e.g. `"America/Toronto"`. The build refuses `"CHANGE_ME"` |
| `locale` | e.g. `"en_US.UTF-8"` |
| `keyboardLayout` | e.g. `"us"` |
| `secrets.admins` | Age public keys (`age1...`) of the people who may decrypt everything, including the fleet seed. Get yours with `age-keygen -y "$SOPS_AGE_KEY_FILE"` |
| `secrets.agePlugins` | Age plugins your key needs, by name: `"yubikey"`, `"tpm"`, `"ledger"`, `"fido2-hmac"`, `"openpgp-card"`, … (nixpkgs' `age-plugin-<name>`). Added to the dev shell, `fleet` and `set-secret`. Default: none (a plain age key) |
| `deployUser` | The admin account `fleet` and Colmena log in as. Must have `sshKeys` |
| `access` | Fleet-wide access defaults, including `access.tailcat.region`. See [Access settings](access.md) |
| `wifi` | Wi-Fi networks every machine and the fleet installer join at boot: `<name> = { ssid = "..."; hidden = false; }`. Passphrase in secrets as `wifi-<name>`. WPA2/WPA3-Personal only. Default: none |
| `users` | Every account, on every machine. See below |

### Users

| Attribute | Meaning | Default |
| --- | --- | --- |
| `description` | display name | the user name |
| `admin` | sudo, and may use nix | `false` |
| `sshKeys` | public keys allowed to log in with SSH | none |
| `extraGroups` | extra groups | none |
| `password` | log in with a password (hash in secrets as `password-hash-<name>`) | `true` for regular users, `false` for admins |

Accounts not listed are removed from the machines (their files in `/home` stay). Root's
password is locked.

## Format and migrations

`site.json`'s `version` is the format of the repo's files. A template reads one format: the
number of its last migration, `migrations/NNN-name.sh`. `fleet migrate` runs the pending ones
in order and sets `version` after each; `fleet update` runs it after updating the template
(see [How to update to a new fleet template](../how-to/update-the-fleet-template.md)).

| `version` | Format |
| --- | --- |
| none | `site.nix` and `hosts.nix` (or `site.json` without a version), passed to mkFleet by `flake.nix`. Still read, with a warning, until format 2 exists |
| `1` | `site.json` and `hosts.json`; `flake.nix` is `fleet.lib.mkFleet { root = ./.; }` |

For changes to the template:

- **A new setting gets its default in the modules**, so a repo without it means the same as
  before, and needs no migration.
- **Only a rename or a removal needs a migration.** Add the next `migrations/NNN-name.sh`: a
  short script, safe to run twice, that changes the files with jq or sed and stops with an
  explanation where it cannot. Copy `tests/formats/current/` to
  `tests/formats/<old version>-<name>/`, bring `current/` to the new format, and set the
  template's `version`. The `migrations` check migrates every past format offline and compares
  it with `current/`; the `migrated` check evaluates `current/`.

## Secrets (`secrets/common.yaml`)

| Key | Needed when |
| --- | --- |
| `tailscale-auth-key` | any machine has `access.tailscale.enable`. Reusable, pre-approved, tagged |
| `password-hash-<user>` | for each user with `password = true` |
| `wifi-<network>` | for each network in `wifi` (site.json or a machine's `machine.wifi`). The build fails without it |
| `tailcat-key-<host>` | for each machine with `access.tailcat.fallback`. Written by `fleet`: do not set it yourself |

Set the others with `set-secret value <name>` or `set-secret password <user>`. Values are typed
with echo off and never written to disk unencrypted.

## Per-machine options

Set these in a machine's entry in `hosts.json` (or its `hosts/<name>/default.nix`).

| Option | Default | Meaning |
| --- | --- | --- |
| `system` | every `systems` entry | CPU architecture: `x86_64-linux` or `aarch64-linux`. Not a NixOS option: it picks which system `nix flake show` lists and which one the machine is built as |
| `machine.disk.manage` | `true` | Partition and format the disk (`fleet install`). `false` keeps the existing disks (`fleet adopt`) |
| `machine.disk.device` | the largest internal disk | The disk to wipe. Chosen from the hardware report: USB disks are ignored, a `/dev/disk/by-id/...` path is preferred, and a tie for largest is an **error** (set it yourself) |
| `machine.disk.encrypt` | `true` | LUKS2 on the root filesystem. Turn off on machines nobody can type a passphrase into |
| `machine.disk.bootMode` | from the hardware report | `"uefi"` or `"bios"` |
| `machine.boot.loader` | `"limine"` | `"limine"` (UEFI and legacy BIOS), `"systemd-boot"` (UEFI only) or `"grub"`. Fixed at install time: `install.json` records it and the machine keeps it. Reinstall to change. On legacy BIOS, `/boot` is a FAT partition unless the loader is GRUB |
| `machine.wifi` | `wifi` from `site.json` | The Wi-Fi networks this machine joins at boot, as NetworkManager system profiles. `{ }` for none. The installer always joins the networks in `site.json` |
| `machine.identity.generation` | `1` | Bump to rotate the machine's identity key |
| `machine.graphics.virtual3d` | `null` (detect) | VMs only: whether the virtual GPU has 3D (virgl). Detected at every boot from the kernel log, since it depends on how the host runs the VM; set `true`/`false` to fix it. The result is in `/run/fleet/graphics` |
| `machine.browser.chromeFlags` | `[ ]` | Extra Chrome flags. The graphics flags are added by Chrome's launcher at every start: the virtual GPU on 3D VMs, Chrome's own software renderer (so WebGL works) on VMs without 3D, nothing on physical machines |
| `hardware.facter.reportPath` | `hosts/<name>/facter.json` if it exists | Set automatically |
| `system.stateVersion` | from `install.json` | Recorded at install. For an adopted machine, set it to the existing value |
| `access.*` | from `site.json` | See [Access settings](access.md) |

## Snapshots

On machines installed by `fleet install`, snapper keeps two configs: `home` (`/home`) and
`root` (`/`). `snapper list` shows `/`, and `snapper -c home list` shows `/home`.
