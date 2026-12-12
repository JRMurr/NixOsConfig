{ config, pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../common

    ./nix-cache.nix
    ./ntfy.nix
    ./ghostty-web.nix
    ./blocky
    ./caddy
    ./dashy.nix
    ./homedash.nix
    ./factorio
    ./lific.nix
    ./lific-r2.nix
    #./freshrss.nix
    #./it-tools.nix
    # ./monitoring
    #./linkding.nix
    #./mopidy.nix
    # ./happy-server.nix
    ./remote-builder.nix
    ./rex.nix
    ./vscode.nix
  ];

  time.timeZone = "America/New_York";
  networking.hostName = "thicc-server";

  myOptions = {
    graphics.enable = false;
    networkShares.enable = true;
    containers.enable = true;
    nixLd.enable = true;
  };

  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
  };

  # Survives the phone roaming between wifi and cell mid-rebuild. Opens
  # UDP 60000-61000 (programs.mosh.openFirewall defaults true).
  programs.mosh.enable = true;
  virtualisation.docker.enable = true;

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "26.05"; # Did you read the comment?
}
