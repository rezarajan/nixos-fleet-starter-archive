{
  description = "My workstation fleet (private): machines, users and secrets";

  inputs = {
    # The fleet template: modules, installer and the `fleet` command. Pin it like any
    # other input; `fleet update` picks up template changes and migrates this repo.
    fleet.url = "github:rezarajan/nixos-fleet-starter";
  };

  # mkFleet finds site.json, hosts.json, hosts/ and secrets/ itself: this file never changes.
  outputs =
    { fleet, ... }:
    fleet.lib.mkFleet { root = ./.; };
}
