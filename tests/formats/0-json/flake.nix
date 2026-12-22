{
  description = "My workstation fleet (private): machines, users and secrets";

  inputs = {
    # The fleet template: modules, installer and the `fleet` command. Pin it like any
    # other input; `nix flake update fleet` picks up template changes.
    fleet.url = "github:rezarajan/nixos-fleet-starter";
  };

  outputs =
    { fleet, ... }:
    fleet.lib.mkFleet {
      # Plain data, changed with `fleet set`, `fleet add`, `fleet user-add` and friends (or by
      # hand). For anything they cannot say, a machine can have hosts/<name>/default.nix.
      site = builtins.fromJSON (builtins.readFile ./site.json);
      hosts = builtins.fromJSON (builtins.readFile ./hosts.json); # the machines
      hostsDir = ./hosts; # what `fleet install` records about each machine
      secretsFile = ./secrets/common.yaml;
    };
}
