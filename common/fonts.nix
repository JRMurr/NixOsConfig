{
  pkgs,
  config,
  lib,
  ...
}:
let
  myNerdFonts = [ "fira-code" ];
  polyBarNerdFonts = [
    "iosevka"
    "fantasque-sans-mono"
    "noto"
    "droid-sans-mono"
    # "Terminus"
  ]; # https://github.com/adi1090x/polybar-themes#fonts

  nerdFonts = builtins.map (font: builtins.getAttr font pkgs.nerd-fonts) (
    myNerdFonts ++ polyBarNerdFonts
  );

  polyBarIconFonts = with pkgs; [
    material-design-icons
    material-icons
  ];

  # DMS's font, for Hyprland's group tabs. Only this file: nixpkgs' google-fonts
  # downloads the whole collection.
  googleSansFlex = pkgs.fetchurl {
    name = "google-sans-flex";
    url = "https://raw.githubusercontent.com/google/fonts/fa826bb2a3e26df8c1bee99351fc0d039aeed7d2/ofl/googlesansflex/GoogleSansFlex%5BROND%2Copsz%2Cslnt%2Cwdth%2Cwght%5D.ttf";
    hash = "sha256-H+9UywVAb5EeSwCVLQP6tAv4eS0OBX3YZYSqADP4PEY=";
    recursiveHash = true;
    downloadToTemp = true;
    postFetch = "install -Dm644 $downloadedFile $out/share/fonts/truetype/GoogleSansFlex.ttf";
  };

  fontPkgs =
    with pkgs;
    (
      # valid font names https://github.com/NixOS/nixpkgs/blob/6ba3207643fd27ffa25a172911e3d6825814d155/pkgs/data/fonts/nerdfonts/shas.nix

      polyBarIconFonts ++ nerdFonts ++ [ googleSansFlex ]
    );
in
{
  fonts = {
    enableDefaultPackages = true;
    packages = fontPkgs;
    fontconfig.defaultFonts.monospace = [ "FiraCode" ];
  };
}
