# Rex Rune: unofficial native Linux client for Rex. Client only; the server is
# common/rex.nix.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  rexRune = inputs.rex-rune.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  config = lib.mkIf config.myOptions.rexRune.enable {
    # Prebuilt by upstream's cachix, which only thicc-server trusts
    # (hosts/thicc-server/nix-cache.nix); other hosts get it through harmonia.
    environment.systemPackages = [ rexRune ];
  };
}
