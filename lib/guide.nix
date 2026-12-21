# The guided side of `fleet` (scripts/fleet-guide.sh, scripts/journeys.txt). It and every step
# it runs use only the programs below and in `tools`, from the Nix store: FLEET_GUIDE_PATH
# replaces PATH. `tools` is what a fleet repo adds (its fleet, set-secret, colmena, ...).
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
      [ gum bubblewrap nix git nano age tailcat coreutils gawk gnugrep gnused ] ++ tools
    );
  };
  text = builtins.readFile ../scripts/fleet-guide.sh;
}
