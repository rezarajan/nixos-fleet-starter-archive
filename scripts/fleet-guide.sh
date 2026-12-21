# The guided side of `fleet`: with no command, or a journey without its host, `fleet` runs this.
# It walks you through each task one step at a time, on gum. Full commands (`fleet install
# front-desk --via ...`) skip it and run directly, as before.
#
#   fleet                          pick a journey from a menu
#   fleet <journey> [name=value]   start or resume one; name=value answers a question
#   fleet status | reset <journey>
#
# Options: -y/--yes (run without asking), -n/--dry-run (only print the commands),
#          --fresh (forget saved progress and answers), --done=<step> (mark a manual step done).
# An answer can also come from the environment: FG_<name>=value.
#
# Before anything runs, a summary shows every answer and every step, and lets you change an
# answer, mark a step done, run, or quit. Each journey below is read twice: once to gather the
# answers and plan the steps (nothing runs), once to run them.
#
# Resumable: answers and finished steps are saved per journey, so running the same journey
# again carries on where it stopped.
#
# Sandboxed and kept out of git: every step runs in a bubblewrap sandbox in which the whole
# system is read-only except the fleet repo, the guide's workspace and the few paths the
# journey names; its temporary files are in the workspace and its RAM folder
# ($XDG_RUNTIME_DIR) is private. The workspace (.fleet-guide/ in a fleet repo) holds the
# guide's state, logs, USB images and bootstrap scripts, and ignores itself in git.

JOURNEYS=(
  "new|Make your private fleet repo from the template"
  "setup|First-time setup: age key, site.nix, secrets"
  "add|Add a machine to hosts.nix"
  "install|Install a machine over the network (it runs Linux and you can reach it)"
  "usb|Install a brand-new PC from a USB stick"
  "reach|Reach a machine that is not on your tailnet, then install it"
  "adopt|Take over an existing NixOS install, keeping its disk"
  "deploy|Deploy changes (and optionally update first)"
  "password|Set or change someone's password"
  "recover|Get back into a machine after a run stopped"
)

die() { printf 'fleet: %s\n' "$*" >&2; exit 1; }
say() { if [ -n "$TTY" ]; then gum style --foreground 212 "$*"; else printf '%s\n' "$*"; fi; }
note() { if [ -n "$TTY" ]; then gum style --faint "$*"; else printf '%s\n' "$*"; fi; }
box() { if [ -n "$TTY" ]; then gum style --border rounded --padding "0 1" "$@"; else printf '  %s\n' "$@"; fi; }
usage() {
  cat >&2 <<EOF
usage: fleet                          pick a journey from a menu
       fleet <journey> [name=value]   start or resume one, guided
       fleet status | reset <journey>
options: -y/--yes  -n/--dry-run  --fresh  --done=<step>   (answers also from FG_<name>=value)
journeys: $(for j in "${JOURNEYS[@]}"; do printf '%s ' "${j%%|*}"; done)
Full commands run directly: fleet install <host> [--via <route>] ... (fleet --help)
EOF
  exit "${1:-2}"
}

# --- Where things live ----------------------------------------------------------------------
# The fleet repo is the nearest folder up with its three files, whether or not version
# control has been started in it yet (a fresh `nix flake new -t` has none).
ROOT=""
d=$PWD
while [ "$d" != / ]; do
  if [ -f "$d/site.nix" ] && [ -f "$d/hosts.nix" ] && [ -f "$d/flake.nix" ]; then ROOT=$d; break; fi
  d=$(dirname "$d")
done
[ -n "$ROOT" ] || ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
if [ -f "$ROOT/site.nix" ] && [ -f "$ROOT/hosts.nix" ]; then
  IN_FLEET=1
  WS=${FLEET_GUIDE_DIR:-$ROOT/.fleet-guide}
else
  IN_FLEET=
  WS=${FLEET_GUIDE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/fleet-guide}
fi
WS=$(realpath -m "$WS")

# Nix only sees a flake's files once the repo has version control of its own (or, inside
# another git repo, it sees none of them).
has_vcs() { [ -e "$ROOT/.git" ] || [ -d "$ROOT/.jj" ]; }

# Whatever the guide writes on its own account must stay out of git: outside the repo, or
# in the workspace, which ignores itself. keep_out NAME checks the path answer NAME, and
# forgets it if refused. The answer is kept as an absolute path.
keep_out() {
  local p
  p=$(realpath -m "${!1}")
  printf '%s' "$p" >"$ST/param/$1"
  printf -v "$1" '%s' "$p"
  case "$p/" in
    "$WS"/*) return 0 ;;
    "$ROOT"/*) if [ -n "$IN_FLEET" ]; then
        rm -f "$ST/param/$1"
        die "$1=${!1} is inside the repo, where git would track it. Choose a path outside it, or in $WS"
      fi ;;
  esac
}

# --- Arguments ------------------------------------------------------------------------------
declare -A CLI=()
JOURNEY="" YES="" DRY="" FRESH="" DONE_IDS=()
for a in "$@"; do
  case "$a" in
    -y | --yes) YES=1 ;;
    -n | --dry-run) DRY=1 ;;
    --fresh) FRESH=1 ;;
    --done=*) DONE_IDS+=("${a#--done=}") ;;
    -h | --help) usage 0 ;;
    -*) usage ;;
    *=*) CLI[${a%%=*}]=${a#*=} ;;
    *) if [ -z "$JOURNEY" ]; then JOURNEY=$a; elif [ "$JOURNEY" = reset ]; then RESET=$a; else usage; fi ;;
  esac
done
TTY=""
if [ -t 0 ] && [ -t 2 ] && [ -z "$YES" ]; then TTY=1; fi

# Everything run from here uses the workspace as its temporary folder.
mkdir -p "$WS/tmp"
export TMPDIR="$WS/tmp"
[ -f "$WS/.gitignore" ] || printf '# fleet-guide workspace: local only, never committed.\n*\n' >"$WS/.gitignore"

progress() { # journey -> "n steps done" or ""
  local n
  n=$(find "$WS/$1/done" -type f 2>/dev/null | wc -l)
  [ "$n" -gt 0 ] && printf 'in progress, %s steps done' "$n"
  true
}

case "$JOURNEY" in
  status)
    for j in "${JOURNEYS[@]}"; do
      name=${j%%|*}
      p=$(progress "$name")
      [ -n "$p" ] || continue
      printf '%-9s %s\n' "$name" "$p"
      for f in "$WS/$name"/param/*; do [ -f "$f" ] && printf '          %s=%s\n' "${f##*/}" "$(<"$f")"; done
    done
    printf 'workspace: %s\n' "$WS"
    exit 0
    ;;
  reset)
    [ -n "${RESET:-}" ] || usage
    rm -rf "${WS:?}/$RESET" && echo "Forgot progress and answers of $RESET."
    exit 0
    ;;
  "")
    [ -n "$TTY" ] || usage
    menu=()
    for j in "${JOURNEYS[@]}"; do
      name=${j%%|*}
      # `new` makes a fleet repo; everything else happens in one.
      if [ -n "$IN_FLEET" ] && [ "$name" = new ]; then continue; fi
      if [ -z "$IN_FLEET" ] && [ "$name" != new ]; then continue; fi
      p=$(progress "$name")
      menu+=("$(printf '%-9s %s%s' "$name" "${j#*|}" "${p:+  ($p)}")")
    done
    [ -n "$IN_FLEET" ] || note "Not in a fleet repo (no site.nix here): only 'new' applies."
    JOURNEY=$(gum choose --header "What do you want to do?" "${menu[@]}") || exit 0
    JOURNEY=${JOURNEY%% *}
    ;;
esac

known=""
for j in "${JOURNEYS[@]}"; do [ "${j%%|*}" = "$JOURNEY" ] && known=1; done
[ -n "$known" ] || die "no journey '$JOURNEY' (see: fleet guide --help)"
[ -n "$IN_FLEET" ] || [ "$JOURNEY" = new ] || die "run '$JOURNEY' from the root of your fleet repo (where site.nix is)"

ST=$WS/$JOURNEY
[ -z "$FRESH" ] || rm -rf "$ST"
mkdir -p "$ST/param" "$ST/done"
for id in "${DONE_IDS[@]}"; do touch "$ST/done/$id"; done
RESUMING=$(progress "$JOURNEY")
[ -z "$RESUMING" ] || note "Resuming $JOURNEY ($RESUMING). Start over with --fresh."

# The age key that sops (and so fleet and set-secret) needs, remembered from `setup`.
if [ -z "${SOPS_AGE_KEY_FILE:-}" ] && [ -f "$WS/setup/param/key" ]; then
  SOPS_AGE_KEY_FILE=$(<"$WS/setup/param/key")
  export SOPS_AGE_KEY_FILE
fi

# --- Answers --------------------------------------------------------------------------------
PHASE=plan
PARAMS=()
declare -A P_PROMPT=() P_RE=() P_CHOICES=()

# ask NAME DEFAULT: ask for an answer, as a list to pick from or as text.
ask() {
  local name=$1 def=$2 choices
  read -ra choices <<<"${P_CHOICES[$name]}"
  if [ "${#choices[@]}" -gt 0 ]; then gum choose --header "${P_PROMPT[$name]}" --selected "$def" "${choices[@]}"
  else gum input --header "${P_PROMPT[$name]}" --value "$def" --width 0; fi
}

# answer NAME VALUE: check, save and set an answer. A changed answer starts the journey over.
answer() {
  local name=$1 v=$2 saved=""
  [ -z "${P_RE[$name]}" ] || [[ $v =~ ${P_RE[$name]} ]] || { note "$name: '$v' is not a valid answer to: ${P_PROMPT[$name]}"; return 1; }
  [ ! -f "$ST/param/$name" ] || saved=$(<"$ST/param/$name")
  if [ -f "$ST/param/$name" ] && [ "$v" != "$saved" ] && [ -n "$(progress "$JOURNEY")" ]; then
    note "$name changed ($saved -> $v): starting $JOURNEY over."
    rm -f "$ST"/done/*
  fi
  printf '%s' "$v" >"$ST/param/$name"
  printf -v "$name" '%s' "$v"
}

# param NAME PROMPT [DEFAULT] [REGEX] [CHOICE...]: set $NAME from name=value, FG_NAME, the
# saved answer, or by asking. REGEX defaults to "non-empty"; pass '' to allow blank. When the
# steps run, the answer settled in the summary is used as is.
param() {
  local name=$1 prompt=$2 def=${3-} env="FG_$1" v
  if [ "$PHASE" = run ]; then printf -v "$name" '%s' "$(<"$ST/param/$name")"; return; fi
  [ -n "${P_PROMPT[$name]+x}" ] || PARAMS+=("$name")
  P_PROMPT[$name]=$prompt P_RE[$name]=${4-.} P_CHOICES[$name]="${*:5}"
  if [ -n "${CLI[$name]+x}" ]; then v=${CLI[$name]}
  elif [ -n "${!env+x}" ]; then v=${!env}
  elif [ -f "$ST/param/$name" ]; then v=$(<"$ST/param/$name")
  elif [ -n "$TTY" ]; then v=$(ask "$name" "$def") || exit 0
  else v=$def; fi
  answer "$name" "$v" || exit 1
}

# pick NAME PROMPT CHOICE...: like param, from a fixed list (the first is the default).
pick() {
  local name=$1 prompt=$2 re
  shift 2
  re="^($(IFS='|'; echo "$*"))$"
  param "$name" "$prompt" "$1" "$re" "$@"
}

# --- The sandbox ----------------------------------------------------------------------------
# Paths a step may write. Everything else is read-only inside the sandbox.
RW=("$WS")
[ -z "$IN_FLEET" ] || RW+=("$ROOT")
mkdir -p "$HOME/.cache/nix" && RW+=("$HOME/.cache/nix") # nix's fetcher and eval caches
[ -S /nix/var/nix/daemon-socket/socket ] || RW+=(/nix)  # single-user nix writes the store itself
IFS=: read -ra extra <<<"${FLEET_GUIDE_RW:-}"
for p in "${extra[@]}"; do [ -z "$p" ] || RW+=("$(realpath -m "$p")"); done
# fleet keeps machine keys in a RAM folder under $XDG_RUNTIME_DIR: give steps a private one.
RUNTIME=""
if [ -n "${XDG_RUNTIME_DIR:-}" ]; then RUNTIME=$XDG_RUNTIME_DIR/fleet-guide; mkdir -p "$RUNTIME"; fi
BWRAP=$(command -v bwrap)

# sandbox [--root DEVICE] SCRIPT: run SCRIPT with bash in the sandbox, from the repo root.
# --root runs it as root (through sudo), where only DEVICE can be written.
sandbox() {
  local args=(--ro-bind / / --dev /dev --proc /proc --unshare-pid --unshare-ipc --die-with-parent)
  local pre=() p
  if [ "$1" = --root ]; then
    pre=(sudo)
    args+=(--dev-bind "$2" "$2")
    shift 2
  else
    for p in "${RW[@]}"; do mkdir -p "$p" && args+=(--bind "$p" "$p"); done
    [ -z "$RUNTIME" ] || args+=(--tmpfs "$RUNTIME" --setenv XDG_RUNTIME_DIR "$RUNTIME")
  fi
  # Run from `nix run` rather than the dev shell: get the shell's tools (fleet, set-secret,
  # colmena) for the step, once the repo can be read by Nix.
  local argv=("$BASH" -c "$1")
  if [ -z "${pre[*]}" ] && [ -n "$IN_FLEET" ] && ! command -v fleet >/dev/null && has_vcs; then
    argv=(nix develop "$ROOT" --command "${argv[@]}")
  fi
  if [ "${FLEET_GUIDE_SANDBOX:-on}" = off ]; then
    (cd "$ROOT" && "${pre[@]}" "${argv[@]}")
  else
    "${pre[@]}" "$BWRAP" "${args[@]}" --chdir "$ROOT" -- "${argv[@]}"
  fi
}

# Refuse to run unsandboxed unless asked to.
check_sandbox() {
  [ -z "${SANDBOX_OK:-}" ] || return 0
  if [ "${FLEET_GUIDE_SANDBOX:-on}" = off ]; then
    note "FLEET_GUIDE_SANDBOX=off: steps run without a sandbox."
  elif ! "$BWRAP" --ro-bind / / --dev /dev true 2>/dev/null; then
    die "cannot make a sandbox (bubblewrap needs unprivileged user namespaces). Fix that, or run with FLEET_GUIDE_SANDBOX=off"
  else
    note "Steps run sandboxed; writable: ${RW[*]}${RUNTIME:+ (and a private $RUNTIME)}"
  fi
  SANDBOX_OK=1
}

# run [--root DEVICE] ID TITLE COMMAND: show the command, then run it in the sandbox, with
# the journey's answers as variables and a private umask. A failure stops the journey;
# running it again resumes here.
run() {
  local root=()
  if [ "$1" = --root ]; then root=(--root "$2"); shift 2; fi
  local id=$1 title=$2 cmd=$3 rc=0
  if [ "$PHASE" = plan ]; then plan "$id" "$title" "$cmd"; return; fi
  if [ -f "$ST/done/$id" ]; then note "✓ $title"; return; fi
  say "▸ $title"
  box "$cmd"
  local f pat
  for f in "$ST"/param/*; do # the answers the command uses
    pat='\$\{?'"${f##*/}"'([^A-Za-z0-9_]|$)'
    if [ -f "$f" ] && [[ $cmd =~ $pat ]]; then note "  ${f##*/}=$(<"$f")"; fi
  done
  local script
  script="$(declare -f add_host)"
  for f in "$ST"/param/*; do [ -f "$f" ] && script+=$'\n'"$(declare -p "${f##*/}")"; done
  script+=$'\n'"umask 077"$'\n'"$cmd"
  printf '%s %s: %s\n' "$(date -Is)" "$id" "$cmd" >>"$ST/log"
  sandbox "${root[@]}" "$script" || rc=$?
  printf '%s %s: exit %s\n' "$(date -Is)" "$id" "$rc" >>"$ST/log"
  [ "$rc" -eq 0 ] || die "'$title' failed (exit $rc). Fix the cause, then run: fleet $JOURNEY"
  touch "$ST/done/$id"
}

# manual ID TITLE TEXT: something only you can do. Without a terminal, stop and say how to
# mark it done.
manual() {
  local id=$1 title=$2 text=$3
  if [ "$PHASE" = plan ]; then plan "$id" "$title (you do this)" ""; return; fi
  if [ -f "$ST/done/$id" ]; then note "✓ $title"; return; fi
  say "▸ $title"
  box "$text"
  if [ -n "$TTY" ]; then
    gum confirm --affirmative "Done" --negative "Not yet" "Done?" || { note "Resume with: fleet $JOURNEY"; exit 0; }
  else
    note "When it is done: fleet $JOURNEY --done=$id"
    exit 3
  fi
  touch "$ST/done/$id"
}

# --- The summary ----------------------------------------------------------------------------
PLAN=() PLAN_IDS=()
plan() { # ID TITLE COMMAND
  local mark="▸"
  [ ! -f "$ST/done/$1" ] || mark="✓"
  PLAN_IDS+=("$1")
  PLAN+=("$mark $2")
  [ -z "$3" ] || [ "$mark" = "✓" ] || PLAN+=("      ${3//$'\n'/$'\n'      }")
}

# summary: show the answers and the planned steps. Returns 0 to run, 1 to plan again.
summary() {
  local lines=("$JOURNEY" "" "Answers") n v pick
  for n in "${PARAMS[@]}"; do v=$(<"$ST/param/$n"); lines+=("  $n = ${v:-(blank)}"); done
  [ "${#PARAMS[@]}" -gt 0 ] || lines+=("  (none)")
  lines+=("" "Steps (✓ done)" "${PLAN[@]/#/  }")
  box "${lines[@]}"
  [ -n "$TTY" ] || return 0
  case $(gum choose "Run" "Change an answer" "Mark a step as done" "Quit") in
    Run) return 0 ;;
    "Change an answer")
      [ "${#PARAMS[@]}" -gt 0 ] || return 1
      pick=$(for n in "${PARAMS[@]}"; do printf '%s = %s\n' "$n" "$(<"$ST/param/$n")"; done | gum choose --header "Which answer?") || return 1
      n=${pick%% = *}
      v=$(ask "$n" "$(<"$ST/param/$n")") || return 1
      answer "$n" "$v" && CLI[$n]=$v
      return 1 ;;
    "Mark a step as done")
      pick=$(for n in "${PLAN_IDS[@]}"; do [ -f "$ST/done/$n" ] || echo "$n"; done | gum choose --header "Which step is already done?") || return 1
      touch "$ST/done/$pick"
      return 1 ;;
    *) note "Nothing was run. Resume with: fleet $JOURNEY"; exit 0 ;;
  esac
}

NEXT=""
finish() {
  rm -f "$ST"/done/*
  say "Finished: $JOURNEY."
  [ -z "$NEXT" ] || note "Next: $NEXT"
}

# add_host NAME ENCRYPT: add NAME as the last entry of hosts.nix, unless it is there.
add_host() {
  set -- "$1" "{ }"
  [ "$encrypt" = yes ] || set -- "$1" "{ machine.disk.encrypt = false; }"
  if grep -Eq "^[[:space:]]*${1}[[:space:]]*=" hosts.nix; then echo "$1 is already in hosts.nix"; return; fi
  awk -v line="  $1 = $2;" '{ l[NR] = $0 } /^}/ { last = NR } END { for (i = 1; i <= NR; i++) { if (i == last) print line; print l[i] } }' \
    hosts.nix >"$TMPDIR/hosts.nix"
  cat "$TMPDIR/hosts.nix" >hosts.nix
  echo "Added: $1 = $2;"
}

# Shared steps.
HOST_RE='^[a-z][a-z0-9-]*$'
VIA_RE='^((tailscale|ssh|tailcat):.+)?$'
# Nix sees only files git knows: git add them, or let jj snapshot them (jj status).
track() { run track "Let Nix see the new files" 'if [ -d .jj ]; then jj status; else git add -A; fi'; }
commit() {
  manual commit "Commit what was recorded" "Review and commit what changed in hosts/ and secrets/ (git status, or jj st)."
}

# --- Journeys -------------------------------------------------------------------------------
# A fleet repo fresh from `nix flake new -t` has no version control, and Nix needs it: start
# it first, whichever journey you picked.
init_repo() {
  if [ -z "$IN_FLEET" ] || has_vcs; then return; fi
  pick vcs "$ROOT has no version control yet, and Nix needs it. Start it with" git jj
  run init "Start version control in $ROOT" 'if [ "$vcs" = jj ]; then jj git init --colocate && jj status; else git init -q && git add -A; fi'
}

journey() {
init_repo
case "$JOURNEY" in
  new)
    param dir "Folder for your new fleet repo" "my-fleet"
    [ ! -f "$ROOT/site.nix" ] || die "you are in a fleet repo already; run 'new' somewhere else"
    RW+=("$(realpath -m "$dir")") # the new repo, and nothing else around it
    param flake "Template to start from" "github:rezarajan/nixos-fleet-starter"
    pick vcs "Version control" git jj
    run create "Make the repo from the template" 'nix flake new -t "$flake" "$dir"'
    run init "Start version control" 'cd "$dir" && if [ "$vcs" = jj ]; then jj git init --colocate && jj status; else git init -q && git add -A; fi'
    NEXT="cd $dir && nix develop, then: fleet setup"
    ;;

  setup)
    param key "Your age key file (kept outside the repo; created if missing)" "${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}"
    keep_out key
    export SOPS_AGE_KEY_FILE="$key"
    RW+=("$(dirname "$key")") # where the key is created, if it is new
    run age-key "Your age key" '[ -e "$key" ] && echo "Using $key" || { mkdir -p "$(dirname "$key")" && age-keygen -o "$key"; }'
    run values "Values for site.nix" 'echo "secrets.admins:      $(age-keygen -y "$key" 2>/dev/null || echo "the recipient your age plugin printed")"
echo "users.admin.sshKeys: $(cat ~/.ssh/id_ed25519.pub 2>/dev/null || echo "your SSH public key")"
echo "access.tailcat.region: one of"; tailcat genkey --region=list'
    run edit-site "Fill in site.nix (timeZone, secrets.admins, users, access, wifi)" '"${EDITOR:-nano}" site.nix'
    run check-site "Check site.nix has no placeholders left" '! grep -n CHANGE_ME site.nix || { echo "site.nix still has CHANGE_ME"; exit 1; }'
    run tailscale-key "Tailscale auth key (Admin > Settings > Keys: reusable, pre-approved, tagged)" 'set-secret value tailscale-auth-key'
    param people "People who log in with a password (space-separated; blank for none)" "user" '^[a-z0-9._ -]*$'
    for u in $people; do run "password-$u" "Password for $u" "set-secret password $u"; done
    param wifi "Wi-Fi networks named in site.nix (space-separated; blank for none)" "" '^[A-Za-z0-9._ -]*$'
    for n in $wifi; do run "wifi-$n" "Passphrase for Wi-Fi network $n" "set-secret value wifi-$n"; done
    track
    manual shell "Remember your key" "Add to your shell profile:  export SOPS_AGE_KEY_FILE=$key"
    NEXT="fleet add"
    ;;

  add)
    param host "Machine name (its hostname and tailnet name)" "" "$HOST_RE"
    pick encrypt "Encrypt its disk? (no if nobody can type a passphrase at boot, e.g. a VM)" yes no
    run hosts-nix "Add $host to hosts.nix" 'add_host "$host" "$encrypt"'
    track
    NEXT="fleet install host=$host  (or fleet usb, reach, adopt)"
    ;;

  install)
    param host "Machine to install" "" "$HOST_RE"
    param via "Route to try first, e.g. tailscale:nixos or ssh:root@192.0.2.10 (blank: its tailnet name, then Tailcat)" "" "$VIA_RE"
    run install "Wipe and install $host" 'fleet install "$host" ${via:+--via "$via"}'
    track
    commit
    ;;

  usb)
    param host "Machine to install" "" "$HOST_RE"
    param out "Where to write the USB image" "$WS/usb/$host.img"
    keep_out out
    run image "Build the USB image" 'mkdir -p "$(dirname "$out")" && fleet image "$host" --out "$out"'
    disks=""
    [ "$PHASE" = run ] || disks=$(sandbox 'lsblk -d -o PATH,SIZE,MODEL,TRAN' 2>/dev/null || true)
    param device "USB stick device. EVERYTHING ON IT IS ERASED.
$disks" "" '^/dev/[A-Za-z0-9/_-]+$'
    run --root "$device" write "Write the image to $device (as root; only $device is writable)" 'dd if="$out" of="$device" bs=4M conv=fsync status=progress'
    manual boot "Boot the PC from the stick" "At the PC: turn Secure Boot off, plug in the stick and a network cable
(or be in range of a Wi-Fi network from site.nix), and boot the stick once.
Wait until $host shows up on your tailnet (tailscale status)."
    run install "Install $host" 'fleet install "$host"'
    track
    commit
    manual unplug "Remove the stick" "Remove the USB stick (or put the internal disk first in the boot order)."
    ;;

  reach)
    param host "Machine to reach" "" "$HOST_RE"
    run address "Its Tailcat address (computed offline)" 'fleet address "$host"'
    run bootstrap "Write the command to paste on it" 'mkdir -p "$WS/reach" && fleet bootstrap "$host" >"$WS/reach/$host.sh" && echo "Saved to $WS/reach/$host.sh"'
    manual send "Send it privately" "Send $WS/reach/$host.sh over a private channel: it holds the machine's key.
Someone at the machine runs it as root and leaves it running."
    run install "Install $host" 'fleet install "$host"'
    run forget "Delete the bootstrap command" 'rm -f "$WS/reach/$host.sh"'
    track
    commit
    ;;

  adopt)
    param host "Machine to adopt" "" "$HOST_RE"
    param via "Route to it, e.g. tailscale:old-name (blank: its tailnet name, then Tailcat)" "" "$VIA_RE"
    manual describe "Describe the existing install" "Create hosts/$host/default.nix with machine.disk.manage = false, its
system.stateVersion and boot loader settings, importing ./hardware-configuration.nix
(copy both from its /etc/nixos/). Save 'nixos-facter' output from it as hosts/$host/facter.json.
See docs/how-to/adopt-a-machine.md."
    track
    run adopt "Adopt $host" 'fleet adopt "$host" ${via:+--via "$via"}'
    commit
    ;;

  deploy)
    pick update "Update first?" no everything fleet-template
    param on "Machines to deploy, comma-separated (blank: all)" "" ''
    run update "Update flake inputs" 'case $update in everything) nix flake update ;; fleet-template) nix flake update fleet ;; *) echo "No update" ;; esac'
    run apply "Deploy" 'colmena apply ${on:+--on "$on"}'
    ;;

  password)
    param user "Whose password" "" '^[A-Za-z0-9._-]+$'
    run set "Set the password for $user" 'set-secret password "$user"'
    run apply "Deploy it" 'colmena apply'
    commit
    ;;

  recover)
    param host "Machine to get back into" "" "$HOST_RE"
    param via "Route to try first (blank: its tailnet name, then Tailcat)" "" "$VIA_RE"
    manual stage "Find where it stopped" "Look at the last stage fleet printed (docs/how-to/recover-from-a-failed-run.md).
Before formatting started, running the same fleet command again is safe."
    run connect "Open a shell on $host" 'fleet connect "$host" ${via:+--via "$via"}'
    manual cleanup "Remove the provisioning access" "Once every access path works, on $host:
  sudo systemctl stop fleet-tailcat-provision && sudo rm -rf /var/lib/fleet-provision"
    ;;
esac
}

# Plan until the summary says run; then run.
while :; do
  PLAN=() PLAN_IDS=()
  journey
  if [ -n "$DRY" ]; then summary; note "Dry run: nothing was run."; exit 0; fi
  summary && break
done
check_sandbox
PHASE=run
journey
finish
