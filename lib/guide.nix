# The guided side of `fleet` (scripts/fleet-guide.sh, scripts/journeys.txt). It and every step
# it runs use only the programs below and in `tools`, from the Nix store: FLEET_GUIDE_PATH
# replaces PATH. `tools` is what a fleet repo adds (its fleet, set-secret, colmena).
{
  pkgs,
  tools ? [ ],
}:
pkgs.writeShellApplication {
  name = "fleet-guide";
  runtimeEnv = {
    FLEET_GUIDE_JOURNEYS = ../scripts/journeys.txt;
    FLEET_GUIDE_PATH = pkgs.lib.makeBinPath (
      with pkgs;
      [
        gum
        bubblewrap
        nix
        git
        jujutsu
        age
        openssh
        sops
        ssh-to-age
        tailcat
        jq
        util-linux
        coreutils
        gawk
        gnugrep
        gnused
        bashInteractive
      ]
      ++ tools
    );
    FLEET_ZONES = "${pkgs.tzdata}/share/zoneinfo"; # time zones, for `fleet setup`
    FLEET_LIB = "${pkgs.path}/lib"; # nixpkgs' lib, to write site.nix
  };
  text = builtins.readFile ../scripts/fleet-guide.sh;
}
