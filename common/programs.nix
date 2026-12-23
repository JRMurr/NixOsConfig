{
  pkgs,
  config,
  inputs,
  ...
}:
let
  nix-inspect = inputs.nix-inspect.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
# TODO: move some of this to homemnager
let
  myOpts = config.myOptions;
  gcfg = myOpts.graphics;
  mcfg = myOpts.musicPrograms;

  myVscode = (pkgs.callPackage ../pkgs/vscode.nix { inherit pkgs inputs; }).myVscode;

  gitpkg = if gcfg.enable then pkgs.gitFull else pkgs.git;

in
with pkgs;
let
  cliPrograms = [
    gitpkg
    gh
    gh-here
    wget
    lsof
    unzip
    # asciinema
    nixpkgs-review
    difftastic
    dig
    nix-prefetch
    nix-output-monitor
    brotli # compression program

    systemctl-tui
    just
    nix-inspect
  ];
  imageStuff = [
    feh
    gimp
  ];
  desktopEnviorment = [
    lxappearance
    arandr
  ];
  video = [
    # streamlink-twitch-gui-bin
    # streamlink
    vlc
  ];
  audio = [ spotify ];
  miscGraphicalPrograms = [
    piper # add mouse hotkeys
    firefox
    chromium
    kitty
    gparted
    baobab # space sniffer alternative
    # pcmanfm
    # libsForQt5.dolphin
    # libsForQt5.dolphin-plugins
    myVscode
    # vscode
    # dbeaver
    deluge

    insomnia # rest client

    # note stuff
    notion-app-enhanced
    obsidian

    # show fonts
    pkgs.gucharmap

    # TODO: calibre removed — broken build in nixpkgs unstable (missing qmake in qt6 setup hook)
    # github-desktop
  ];

  musicPrograms = lib.optionals mcfg.enable [
    audacity
    bespokesynth-with-vst2
  ];

  allGraphicalPrograms =
    if gcfg.enable then
      miscGraphicalPrograms
      ++ video
      ++ desktopEnviorment
      ++ imageStuff
      ++ audio
      ++ musicPrograms
    else
      [ ];
in
{
  # these two are for vscode to stop yelling at me
  programs.dconf.enable = true;
  services.gnome.gnome-keyring.enable = true;

  # fusermount3, for rextile's mount (common/homemanager/rextile.nix)
  programs.fuse.enable = lib.mkIf myOpts.rextile.enable true;

  environment.systemPackages = cliPrograms ++ allGraphicalPrograms;
}
