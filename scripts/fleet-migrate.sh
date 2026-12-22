# fleet-migrate: bring a fleet repo's files to the format this fleet reads (`fleet migrate`).
# The format is site.json's `version` (0 when it has none, or there is no site.json yet).
# migrations/NNN-name.sh turns format NNN-1 into NNN; this runs the pending ones in order, in
# the repo, and records the version after each. It never commits: review the diff.
die() { echo "fleet-migrate: $*" >&2; exit 1; }
[ -f site.json ] || [ -f site.nix ] || die "run this in a fleet repo"
v=0
[ ! -f site.json ] || v=$(jq '.version // 0' site.json)
ms=("$FLEET_MIGRATIONS"/*.sh)
latest=$(basename "${ms[-1]}")
latest=$((10#${latest%%-*}))
[ "$v" -le "$latest" ] || die "this repo is format $v, newer than this fleet (format $latest): run fleet update"
for m in "${ms[@]}"; do
  n=$(basename "$m" .sh)
  [ "$((10#${n%%-*}))" -gt "$v" ] || continue
  echo "fleet-migrate: $n" >&2
  bash -euo pipefail "$m"
  v=$((10#${n%%-*}))
  jq --argjson v "$v" '.version = $v' site.json >site.json.new && mv site.json.new site.json
done
echo "fleet-migrate: this repo is format $v, the one this fleet reads" >&2
