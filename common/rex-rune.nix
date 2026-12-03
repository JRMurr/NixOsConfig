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
    environment.systemPackages = [ rexRune ];

    # Upstream's prebuilt binaries. Hits only while the input keeps its own nixpkgs.
    nix.settings = {
      substituters = [ "https://rex-rune.cachix.org" ];
      trusted-public-keys = [ "rex-rune.cachix.org-1:a4YAUumUdnqntmKL5x1x7tg5v6JQ7Th2S8oBIZlO71E=" ];
    };
  };
}
