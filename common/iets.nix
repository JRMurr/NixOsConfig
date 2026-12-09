# iets: Rust Nix evaluator. Classic mode puts it under the `nix`, `nix-build`,
# etc. names; whatever it doesn't implement execs the real Nix.
#
# Not upstream's nixosModules.default: importing it installs iets on every
# host, enabled or not.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  iets = inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  config = lib.mkIf config.myOptions.iets.enable {
    # nixos-rebuild and nh only see nix.package.
    nix.package = inputs.iets.lib.mkClassic pkgs iets pkgs.nix;

    # The direnvrc below calls `iets` by name.
    environment.systemPackages = [ iets ];

    # iets's own `use flake`: nix-direnv's shells out to nix commands iets
    # doesn't implement, logging a fallback line per flake input.
    home-manager.sharedModules = [
      {
        programs.direnv = {
          nix-direnv.enable = lib.mkForce false;
          stdlib = builtins.readFile "${inputs.iets}/nix/direnvrc";
        };
      }
    ];
  };
}
