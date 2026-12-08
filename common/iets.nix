# iets: Rust Nix evaluator. Classic mode puts it under the `nix`, `nix-build`,
# etc. names; whatever it doesn't implement execs the real Nix.
#
# Not upstream's nixosModules.default: importing it installs iets on every
# host, enabled or not.
# TODO: try iets's direnv `use flake` (nix/direnvrc upstream) in place of
# nix-direnv, through home-manager's programs.direnv.stdlib
# (common/homemanager/direnv.nix).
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
  };
}
