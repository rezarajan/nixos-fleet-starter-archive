# Guided `fleet [<journey>] [name=value ...] [--yes] [--fresh]`: answer, check the summary, run.
# Journeys are data (journeys.txt); answers and progress live in the git-ignored workspace, so
# runs resume. Steps run in bubblewrap, with a clean environment and Nix-store programs only.
export PATH=$FLEET_GUIDE_PATH
J=$FLEET_GUIDE_JOURNEYS
die() { gum log --level error "$*"; exit 1; }
d=$PWD
while [ "$d" != / ] && [ ! -f "$d/site.nix" ]; do d=$(dirname "$d"); done
if [ -f "$d/site.nix" ]; then ROOT=$d WS=$d/.fleet-guide
else ROOT=$PWD WS=${XDG_STATE_HOME:-$HOME/.local/state}/fleet-guide; fi
mkdir -p "$WS/xdg" "$WS/run" "$WS/tmp" && echo '*' >"$WS/.gitignore" && touch "$WS/answers"
A=$WS/answers

journey="" yes="" fresh="" sets=()
for a in "$@"; do
  case $a in --yes) yes=1 ;; --fresh) fresh=1 ;; *=*) sets+=("$a") ;; *) journey=$a ;; esac
done
[ -n "$journey" ] || journey=$(grep '^## ' "$J" | cut -c4- | gum choose --header "What do you want to do?" | cut -d' ' -f1)
[ -n "$journey" ] || exit 0
body=$(awk -v j="$journey" '/^## /{on=($2==j); next} on && NF && !/^#/' "$J")
[ -n "$body" ] || die "no journey '$journey'"
mapfile -t steps < <(grep -v '^? ' <<<"$body")
mapfile -t asks < <(grep '^? ' <<<"$body")
P=$WS/$journey.done
[ -z "$fresh" ] || rm -f "$P"

get() { sed -n "s/^$1=//p" "$A" | tail -1; }
put() { { grep -v "^$1=" "$A" || true; printf '%s=%s\n' "$1" "$2"; } >"$A.new"; mv "$A.new" "$A"; }
progress() { cat "$P" 2>/dev/null || echo 0; }
for s in "${sets[@]}"; do # a changed answer starts the journey over
  grep -qxF -- "$s" "$A" || { put "${s%%=*}" "${s#*=}"; rm -f "$P"; }
done

# Ask for what is missing, then show the summary until you choose Run.
while :; do
  shown=()
  for q in "${asks[@]}"; do
    read -r _ n _ q <<<"$q"
    if ! grep -q "^$n=" "$A"; then
      [ -t 0 ] || die "$journey needs $n: give $n=..."
      put "$n" "$(gum input --header "$q" --width 0)" || exit 0
    fi
    shown+=("  $n = $(get "$n")")
  done
  [ -z "$yes" ] || break
  i=0 list=()
  for s in "${steps[@]}"; do i=$((i + 1)); m=" "; [ "$i" -gt "$(progress)" ] || m="✓"; list+=("  $m $i. $s"); done
  gum style --border rounded --padding "0 1" "$journey" "" "Answers" "${shown[@]}" "" "Steps" "${list[@]}"
  case $(gum choose Run "Change an answer" "Start over" Quit) in
    Run) break ;;
    "Change an answer") n=$(printf '%s\n' "${shown[@]}" | gum choose | awk '{print $1}') &&
      put "$n" "$(gum input --header "$n" --value "$(get "$n")" --width 0)" && rm -f "$P" ;;
    "Start over") rm -f "$P" ;;
    *) exit 0 ;;
  esac
done

sandbox() {
  local e=(--clearenv --setenv PATH "$PATH" --setenv HOME "$HOME" --setenv TERM "${TERM:-dumb}"
    --setenv LANG "${LANG:-C.UTF-8}" --setenv TMPDIR "$WS/tmp" --setenv XDG_RUNTIME_DIR "$WS/run"
    --setenv FLEET_WS "$WS" --setenv NIX_CONFIG "experimental-features = nix-command flakes")
  local x n v key=${SOPS_AGE_KEY_FILE:-$(get key)}
  for x in config cache state data; do e+=(--setenv "XDG_${x^^}_HOME" "$WS/xdg/$x"); done
  [ -z "$key" ] || e+=(--setenv SOPS_AGE_KEY_FILE "$key")
  [ -z "${SSH_AUTH_SOCK:-}" ] || e+=(--setenv SSH_AUTH_SOCK "$SSH_AUTH_SOCK")
  while IFS='=' read -r n v; do [ -z "$n" ] || e+=(--setenv "$n" "$v"); done <"$A"
  bwrap --ro-bind / / --dev /dev --proc /proc --bind "$ROOT" "$ROOT" --bind "$WS" "$WS" \
    --tmpfs "$WS/run" --die-with-parent "${e[@]}" --chdir "$ROOT" -- "$BASH" -c "$1"
}

i=0
for s in "${steps[@]}"; do
  i=$((i + 1))
  [ "$i" -gt "$(progress)" ] || continue
  gum style --foreground 212 "▸ $s"
  sandbox "$s" || die "step $i failed. Fix the cause, then run: fleet $journey"
  echo "$i" >"$P"
done
rm -f "$P"
gum style --foreground 212 "Done: $journey"
