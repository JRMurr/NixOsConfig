{
  # type: pkgs :: Pkgs
  pkgs ? (import ../pinned_from_flake.nix { }).pkgs,
  ...
}:

{
  # ccusage = pkgs.callPackage ./ccusage.nix { };

  glance = pkgs.callPackage ./glance.nix { buildGoModule = pkgs.buildGo122Module; };

  happy-server = pkgs.callPackage ./happy-server.nix { };

  gh-here = pkgs.callPackage ./gh-here.nix { };

  herdr = pkgs.callPackage ./herdr.nix { };

  lific = pkgs.callPackage ./lific.nix { };

  polybar-spotify = pkgs.callPackage ./polybar-spotify { player = "YoutubeMusic"; };

  rex-show = pkgs.callPackage ./rex-show/package.nix { };
}
