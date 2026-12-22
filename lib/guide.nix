# The guided side of `fleet` (scripts/fleet-guide.sh, scripts/journeys.txt). It and every step
# it runs use only the programs below and in `tools`, from the Nix store: FLEET_GUIDE_PATH
# replaces PATH. `tools` is what a fleet repo adds (its fleet, set-secret, colmena).
{
  pkgs,
  tools ? [ ],
}:
let
  # Reads and changes the fleet's settings (site.json, hosts.json): the guide's `set`, `add`, ...
  fleetConfig = pkgs.writeShellApplication {
    name = "fleet-config";
    excludeShellChecks = [ "SC2016" ]; # the jq programs are in single quotes on purpose
    runtimeInputs = with pkgs; [
      jq
      sops
      tailcat
      gawk
      gnugrep
      gnused
      coreutils
    ];
    runtimeEnv = {
      FLEET_SETTINGS = ../scripts/settings.txt; # every setting, and its valid values
      FLEET_ZONES = "${pkgs.tzdata}/share/zoneinfo";
      FLEET_LOCALES = "${pkgs.glibc}/share/i18n/locales";
      FLEET_XKB = "${pkgs.xkeyboard_config}/share/X11/xkb/rules/base.lst";
      FLEET_AGE_PLUGINS = pkgs.lib.concatStringsSep " " (
        map (pkgs.lib.removePrefix "age-plugin-") (
          pkgs.lib.filter (pkgs.lib.hasPrefix "age-plugin-") (builtins.attrNames pkgs)
        )
      );
    };
    text = builtins.readFile ../scripts/fleet-config.sh;
  };
  # Brings a fleet repo's files to the format this fleet reads: the guide's `migrate`.
  fleetMigrate = pkgs.writeShellApplication {
    name = "fleet-migrate";
    runtimeInputs = with pkgs; [
      jq
      nix
      gnused
      gnugrep
      coreutils
      bash
    ];
    # The migrations, checked by shellcheck like the scripts here.
    runtimeEnv.FLEET_MIGRATIONS =
      pkgs.runCommand "fleet-migrations" { nativeBuildInputs = [ pkgs.shellcheck ]; }
        ''
          shellcheck -s bash -e SC2016 ${../migrations}/*.sh # Nix, jq and sed programs are in single quotes on purpose
          cp -r ${../migrations} $out
        '';
    text = builtins.readFile ../scripts/fleet-migrate.sh;
  };
in
pkgs.writeShellApplication {
  name = "fleet-guide";
  passthru.migrate = fleetMigrate; # for the root flake's migration check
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
      ++ [
        fleetConfig
        fleetMigrate
      ]
      ++ tools
    );
    FLEET_ZONES = "${pkgs.tzdata}/share/zoneinfo"; # time zones, for `fleet setup`
  };
  text = builtins.readFile ../scripts/fleet-guide.sh;
}
