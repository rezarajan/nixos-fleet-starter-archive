# `lib.mkFleet`: a fleet repo's flake.nix calls `fleet.lib.mkFleet { root = ./.; }` (and may add
# `modules` or `systems`). The file names are decided here, so renaming one never means editing
# a repo's flake.nix: a migration moves the files, and this reads them where they now are.
#
# site.json's `version` must be `version`, the format this fleet reads (its last migration). If
# not, this stops with what to run, before anything else is evaluated.
{
  lib,
  build, # mkFleet.nix: the fleet, from the data
  version,
}:
let
  migrate = "run `fleet migrate` in the repo (or, if `fleet` itself fails: nix run --inputs-from . fleet -- migrate), review the diff, then commit it";
in
args:
if args ? root then
  let
    file = name: args.root + "/${name}";
    site = if builtins.pathExists (file "site.json") then lib.importJSON (file "site.json") else { };
    v = site.version or 0;
  in
  if v < version then
    throw "fleet: this repo's files are format ${toString v}, and this fleet reads format ${toString version}: ${migrate}."
  else if v > version then
    throw "fleet: this repo's files are format ${toString v}, newer than this fleet reads (${toString version}): update its fleet input with `nix run --inputs-from . fleet -- update`."
  else
    build (
      {
        inherit site;
        hosts = lib.importJSON (file "hosts.json");
        hostsDir = file "hosts";
        secretsFile = file "secrets/common.yaml";
      }
      // removeAttrs args [ "root" ] # modules, systems (and, in the checks here, secretsFile)
    )
# Format 0: flake.nix passes site, hosts, hostsDir and secretsFile itself (from site.nix and
# hosts.nix, or site.json without a version). Read, with a warning, for this one format only:
# delete this branch when migrations/002 is added.
else
  lib.warn "fleet: this repo is in an old format, still read for now but not after the next change: ${migrate}." (
    build args
  )
