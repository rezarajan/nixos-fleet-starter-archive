# Guided `fleet`

*Reference: `fleet` with no command, or a journey, walks you through a task. Resumable, and
sandboxed.*

Run `fleet` on its own and pick what you want to do. Each journey asks only for what it needs,
shows a summary you can change, and then runs the same commands the how-to guides use
(`fleet install`, `set-secret`, `colmena`, `git`). Full commands still run directly, exactly as
in [the `fleet` command](fleet-cli.md):

| You type | What runs |
| --- | --- |
| `fleet` | the menu |
| `fleet install` (no host), `fleet adopt` (no host) | that journey, guided |
| `fleet install front-desk --via tailscale:nixos` | `fleet install` directly, as always |
| `fleet setup`, `fleet add host=front-desk`, ... | that journey, guided |
| `fleet status`, `fleet reset <journey>` | journeys in progress / forget one |
| `fleet guide --help` | the guide's options |

Outside the dev shell, `nix run fleet` (after `nix registry add fleet
github:rezarajan/nixos-fleet-starter`, once), or `nix run github:rezarajan/nixos-fleet-starter`,
runs your fleet repo's own `fleet` when you are in one, from any folder in it. Anywhere else it
runs the guide: to make a fleet repo (`new`), or in one fresh from `nix flake new -t`. In the
fleet repo, plain `nix run` runs `fleet` too. A fleet
repo is found by its files (`flake.nix`, `site.nix`, `hosts.nix`). If it has no version control
yet, every journey's first step starts it (git or jj), because Nix sees only files that git
knows about. After that, each step runs in the repo's dev shell.

## Journeys

| Journey | Does | Answers (`name=value`) |
| --- | --- | --- |
| `new` | Makes your fleet repo from the template | `dir`, `flake`, `vcs` (`git`/`jj`) |
| `setup` | Age key, `site.nix` values, the secrets | `key`, `people`, `wifi` (space-separated) |
| `add` | Adds a machine to `hosts.nix` | `host`, `encrypt` (`yes`/`no`) |
| `install` | `fleet install` over the network | `host`, `via` (optional route) |
| `usb` | Builds the USB image, writes it, then installs | `host`, `out`, `device` |
| `reach` | Bootstrap command for a machine not on your tailnet, then install | `host` |
| `adopt` | `fleet adopt` an existing NixOS install | `host`, `via` |
| `deploy` | Optional update, then `colmena apply` | `update` (`no`/`everything`/`fleet-template`), `on` |
| `password` | `set-secret password`, then deploy | `user` |
| `recover` | Reconnect after a stopped run | `host`, `via` |

## The summary

Nothing runs until you have seen a summary of every answer and every step (with the command
it runs), and chosen **Run**. From the summary you can also **change an answer** (it is
checked again, and the plan is rebuilt), **mark a step as done**, or **quit**. After Run,
steps run in order; a step only you can do (booting a USB stick, committing) asks "Done?".

## Answers

Each answer comes from, in order: `name=value` on the command line, the environment variable
`FG_<name>`, the saved answer, or a question. Only answers you have not given are asked;
every answer can be changed in the summary. Changing an answer while a journey is in progress
starts that journey over.

## Options

| Option | Meaning |
| --- | --- |
| `-n`, `--dry-run` | Show the summary, run nothing |
| `-y`, `--yes` | Show the summary and run without asking. A step only you can do stops the run (exit 3) and says how to mark it done |
| `--done=<step>` | Mark a step done, e.g. `fleet usb --done=boot` |
| `--fresh` | Forget the journey's progress and answers first |

## Resuming

Every finished step is recorded. Run the same journey again and its summary shows what is
done (✓); Run carries on from the first step that isn't, including one that failed. A finished
journey clears its progress and keeps its answers.

## The sandbox

Every step runs in a [bubblewrap](https://github.com/containers/bubblewrap) sandbox:

| Inside the sandbox | |
| --- | --- |
| Read-only | the whole system, your home folder included (so `fleet` can read your SSH and age keys) |
| Writable | the fleet repo, the workspace, nix's cache (`~/.cache/nix`), and what the journey names: the folder of a new age key (`setup`), the new repo (`new`). Add more with `FLEET_GUIDE_RW=<dir>:<dir>` |
| Private | `$XDG_RUNTIME_DIR` (the RAM folder `fleet` keeps machine keys in): empty, and gone when the step ends |
| Shared | the network, the Nix daemon, your SSH agent and terminal |

Writing the USB stick needs root: that one step runs the sandbox through `sudo`, with only the
stick's device writable. Steps run with `umask 077`, from the repo root.

If a sandbox cannot be made (bubblewrap needs unprivileged user namespaces), the guide stops
rather than run unsandboxed. `FLEET_GUIDE_SANDBOX=off` runs the steps without one, if you
choose to.

## Kept out of git

Everything the guide keeps is in one workspace, which ignores itself:

| Where | When |
| --- | --- |
| `.fleet-guide/` in your fleet repo | in a fleet repo. It holds its own `.gitignore` (`*`), and the template ignores it too |
| `$XDG_STATE_HOME/fleet-guide` | elsewhere (`new`) |
| `$FLEET_GUIDE_DIR` | if set |

| In the workspace | What |
| --- | --- |
| `<journey>/param/`, `<journey>/done/` | answers and finished steps |
| `<journey>/log` | each command run, with its exit status (never its output) |
| `tmp/` | `TMPDIR` for every step |
| `usb/<host>.img` | USB images, by default |
| `reach/<host>.sh` | the bootstrap command (it holds the machine's key; deleted once installed) |

Paths you give for the guide's own output (`key`, `out`) are refused if they point anywhere in
the repo outside the workspace. The files a journey is *meant* to change (`hosts.nix`,
`site.nix`, `hosts/`, `secrets/`) are the ones you commit, as in the how-to guides. No secret
is ever saved: `set-secret` asks for those itself.
