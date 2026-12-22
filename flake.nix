{
  description = "NixOS workstation fleet template: KDE Plasma desktops, provisioned and managed remotely";

  # This repo is a TEMPLATE. It holds no real machines, keys or secrets. Your fleet lives in
  # a private repo that imports this one and calls `lib.mkFleet` (see README, or start one
  # with `nix flake init -t <this repo>`).

  inputs = {
    # Current stable release. pdfcraft, wordcraft and gridcraft are all in it.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:zhaofengli/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The kexec installer that `fleet install` builds on (installer/).
    nixos-images = {
      url = "github:nix-community/nixos-images";
      inputs.nixos-stable.follows = "nixpkgs";
      inputs.nixos-unstable.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = nixpkgs.lib;
      build = import ./lib/mkFleet.nix { inherit inputs; };
      # The format of a fleet repo's files (site.json's `version`): its last migration's number.
      version = lib.toIntBase10 (
        lib.head (lib.splitString "-" (lib.last (builtins.attrNames (builtins.readDir ./migrations))))
      );
      mkFleet = import ./lib/repo.nix { inherit lib build version; };
      guide = self.packages.${system}.guide;

      # The skeleton from template/, filled with placeholder values. Only used to check that
      # the template evaluates; it is never deployed.
      templateSite = builtins.fromJSON (builtins.readFile ./template/site.json);
      example = build {
        site = lib.recursiveUpdate templateSite {
          timeZone = "UTC";
          users.admin.sshKeys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPlaceholderPlaceholderPlaceholderPlace example" ];
          access.tailcat.allowedClients = [ "nodekey:0000000000000000000000000000000000000000000000000000000000000000" ];
          access.tailcat.region = 1;
          # Exercises the Wi-Fi path in the example host and the installer.
          wifi.office.ssid = "Office Wi-Fi";
        };
        hosts = builtins.fromJSON (builtins.readFile ./template/hosts.json);
        hostsDir = ./template/hosts;
        secretsFile = ./template/secrets/common.yaml.example;
        modules = [
          (
            { lib, ... }:
            {
              sops.validateSopsFiles = false;
              hardware.facter.reportPath = lib.mkForce null;
              hardware.facter.report = lib.mkForce {
                version = 1;
                system = system;
                virtualisation = "none";
                uefi.supported = true;
                hardware.cpu = [ { architecture = "x86_64"; vendor_name = "GenuineIntel"; } ];
                hardware.disk = [
                  {
                    sysfs_device_link = "/devices/pci0000:00/0000:00:1d.0/nvme";
                    unix_device_names = [ "/dev/disk/by-id/nvme-Example_SSD_123" "/dev/nvme0n1" ];
                    resources = [ { type = "size"; unit = "sectors"; value_1 = 1000215216; value_2 = 512; } ];
                  }
                ];
              };
            }
          )
        ];
      };
    in
    {
      lib = { inherit mkFleet; };

      # `nix run github:rezarajan/nixos-fleet-starter` (or `nix run fleet`, with the name in your
      # flake registry): in a fleet repo, that repo's own `fleet`, starting version control
      # first if it has none (Nix needs it); anywhere else, the guide's `new`. `migrate` and
      # `update` run here, without evaluating the repo: they are what make it evaluate again.
      packages.${system} = {
        guide = import ./lib/guide.nix { inherit pkgs; };
        default = pkgs.writeShellApplication {
          name = "fleet";
          runtimeInputs = [ pkgs.nix pkgs.coreutils ];
          text = ''
            fleetRepo() { [ -f "$1/site.json" ] || [ -f "$1/site.nix" ]; } # site.nix: format 0
            d=$PWD
            while [ "$d" != / ] && ! fleetRepo "$d"; do d=$(dirname "$d"); done
            fleetRepo "$d" || exec ${guide}/bin/fleet-guide new "$@"
            cd "$d"
            [ -e .git ] || [ -d .jj ] || ${guide}/bin/fleet-guide init --yes
            case ''${1:-} in migrate | update) exec ${guide}/bin/fleet-guide "$@" ;; esac
            [ -f site.json ] || echo "fleet: this repo is in the old format (site.nix): nix run github:rezarajan/nixos-fleet-starter -- update" >&2
            exec nix run "$d#fleet" -- "$@"
          '';
        };
      };
      apps.${system}.default = {
        type = "app";
        program = "${self.packages.${system}.default}/bin/fleet";
      };

      templates.default = {
        path = ./template;
        description = "A private fleet repo: site.json, hosts.json, hosts/, secrets/";
        welcomeText = ''
          Fleet repo created. Next, from inside it:

              nix run github:rezarajan/nixos-fleet-starter
              (or `nix run fleet`, after `nix registry add fleet github:rezarajan/nixos-fleet-starter`)

          It starts version control (Nix needs it), then walks you through setup, adding and
          installing machines, and day-to-day work. By hand instead: `git init && git add -A`
          (or `jj git init --colocate && jj st`), then `nix develop`, then `fleet`.
        '';
      };

      # `nix flake check` evaluates the example host and the installer, and makes sure no
      # real config has crept into this template repo.
      checks.${system} = {
        # The disk is chosen from the hardware report, and Limine is the default loader. The
        # template is in the current format.
        example-defaults =
          let
            c = example.nixosConfigurations.example-pc.config;
          in
          assert (mkFleet { root = ./template; }) ? nixosConfigurations;
          assert c.machine.disk.device == "/dev/disk/by-id/nvme-Example_SSD_123";
          assert c.machine.boot.loader == "limine";
          assert c.boot.loader.limine.enable;
          assert c.networking.networkmanager.ensureProfiles.profiles ? fleet-wifi-office;
          pkgs.writeText "example-defaults" "ok";
        # Every supported boot loader on the firmware it supports evaluates to a full system.
        boot-loaders =
          let
            variant =
              loader: mode:
              (example.nixosConfigurations.example-pc.extendModules {
                modules = [
                  {
                    machine.boot.loader = loader;
                    machine.disk.bootMode = mode;
                  }
                ];
              }).config.system.build.toplevel.drvPath;
          in
          pkgs.writeText "boot-loaders" (
            builtins.unsafeDiscardOutputDependency (
              lib.concatStringsSep "\n" [
                (variant "limine" "uefi")
                (variant "limine" "bios")
                (variant "systemd-boot" "uefi")
                (variant "grub" "uefi")
                (variant "grub" "bios")
              ]
            )
          );
        example-host = pkgs.writeText "example-host" (builtins.unsafeDiscardOutputDependency example.nixosConfigurations.example-pc.config.system.build.toplevel.drvPath);
        # The guide builds, which runs shellcheck over it (and the migrations).
        inherit guide;
        # A repo in each past format (tests/formats/<version>-*) migrates to tests/formats/current
        # (its flake.nix: the template's), and a second run changes nothing. Offline: the
        # migrations need no network and no store.
        migrations = pkgs.runCommand "migrations" { nativeBuildInputs = [ guide.migrate pkgs.jq pkgs.diffutils ]; } ''
          export HOME=$TMPDIR
          for f in ${./tests/formats}/[0-9]*; do
            echo "migrating $(basename "$f")"
            cp -r "$f" repo && chmod -R u+w repo && cd repo
            fleet-migrate
            cp -r . ../once
            fleet-migrate
            diff -r ../once .
            diff flake.nix ${./template/flake.nix}
            for x in site.json hosts.json; do diff <(jq -S . $x) <(jq -S . ${./tests/formats/current}/$x); done
            test ! -e site.nix && test ! -e hosts.nix
            cd .. && rm -rf repo once
          done
          touch $out
        '';
        # ...and that result evaluates, as a repo's flake.nix calls it.
        migrated = pkgs.writeText "migrated" (
          builtins.unsafeDiscardOutputDependency
            (mkFleet {
              root = ./tests/formats/current;
              # No secrets in this repo: the template's example stands in for them.
              secretsFile = ./template/secrets/common.yaml.example;
              modules = [ { sops.validateSopsFiles = false; } ];
            }).nixosConfigurations.pc.config.system.build.toplevel.drvPath
        );
        installer = pkgs.writeText "installer" (builtins.unsafeDiscardOutputDependency example.packages.${system}.installer.drvPath);
        no-real-config = pkgs.runCommand "no-real-config" { } ''
          cd ${./.}
          bad=$(find . \( -path ./template -prune \) -o \( -name '*.yaml' -path '*/secrets/*' ! -name '*.example' -print \) -o \( -name '.sops.yaml' -print \) -o \( -path '*/extra/*' -print \))
          if [ -n "$bad" ]; then
            echo "Real config found in the template repo (move it to your private fleet repo):" >&2
            echo "$bad" >&2
            exit 1
          fi
          touch $out
        '';
      };

      # For working on the template itself.
      devShells.${system}.default = example.devShells.${system}.default;

      formatter.${system} = pkgs.nixfmt-rfc-style;
    };
}
