# The guided side of `fleet` (scripts/fleet-guide.sh): `fleet` with no command, or a journey,
# runs it. It needs nothing from a fleet's configuration, so the template flake exposes it
# too, for `new` (`nix run github:rezarajan/nixos-fleet-starter`).
{ pkgs }:
pkgs.writeShellApplication {
  name = "fleet-guide";
  runtimeInputs = [
    pkgs.gum
    pkgs.git
    pkgs.gawk
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnugrep
    pkgs.util-linux # lsblk
    pkgs.bubblewrap # the sandbox every step runs in
  ];
  # Step commands are single-quoted on purpose (expanded when they run), and answers are set
  # by name with printf -v and read by those commands, which shellcheck cannot see.
  excludeShellChecks = [
    "SC2016"
    "SC2034"
    "SC2154"
  ];
  text = builtins.readFile ../scripts/fleet-guide.sh;
}
