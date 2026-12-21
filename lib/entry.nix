# What `nix run github:rezarajan/nixos-fleet-starter` runs, or `nix run fleet` once the name is
# in your flake registry (`nix registry add fleet github:rezarajan/nixos-fleet-starter`):
#   - in a fleet repo: that repo's own `fleet`, the version its flake.lock pins
#   - in a fleet repo with no version control yet (fresh from `nix flake new -t`), or anywhere
#     else: the guide, which starts version control, or makes a fleet repo (`new`)
{ pkgs, guide }:
pkgs.writeShellApplication {
  name = "fleet";
  text = ''
    root=""
    d=$PWD
    while [ "$d" != / ]; do
      if [ -f "$d/site.nix" ] && [ -f "$d/hosts.nix" ] && [ -f "$d/flake.nix" ]; then root=$d; break; fi
      d=$(dirname "$d")
    done
    if [ -n "$root" ] && { [ -e "$root/.git" ] || [ -d "$root/.jj" ]; }; then
      cd "$root"
      exec nix run "$root#fleet" -- "$@"
    fi
    exec ${guide}/bin/fleet-guide "$@"
  '';
}
