{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ../../common

    ./graphics.nix
    ./networking.nix
    ./mic.nix
    ./gaming.nix
    ./udisk.nix
    ./programs.nix
  ];

  boot.loader = {
    systemd-boot = {
      # using Lanzaboote
      enable = pkgs.lib.mkForce false;
      consoleMode = "auto";
    };
    efi.canTouchEfiVariables = true;
  };

  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl";
  };

  environment = {
    systemPackages = [
      pkgs.sbctl
    ];
  };

  myOptions.musicPrograms.enable = true;
  myOptions.terminal = "kitty";
  myOptions.waypipe.enable = true;
  myOptions.rexRune.enable = true;
  myOptions.rextile.enable = true;
  home-manager.users.jr.services.rextile.settings.programs."com.superlogical.fs.browser" =
    ''${lib.getExe pkgs.kitty} --class "$REXTILE_CLASS" rextile pane "$REX_SESSION" "$REX_BLOCK"'';
  myOptions.rex.enable = true;
  myOptions.rex.tailnet.enable = false;

  # Set your time zone.
  time.timeZone = "America/New_York";

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  #   pinentryFlavor = "gnome3";
  # };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  hardware = {
    graphics = {
      enable = true;
      #setLdLibraryPath = true;
    };
  };

  services = {
    fstrim.enable = true;
    blueman.enable = true;
    ratbagd.enable = true; # for mouse
    #  fwupd.enable = true;
    # acpid.enable = true;
    #tlp.enable = true;
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "20.03"; # Did you read the comment?

  # auto upgrade with nixos-rebuild switch --upgrade
  system.autoUpgrade.enable = false;
  system.autoUpgrade.allowReboot = true;
  system.autoUpgrade.flake = "github:JRMurr/NixOsConfig";

  # nix = {
  #   package = pkgs.nixUnstable;
  #   extraOptions = ''
  #     experimental-features = nix-command
  #   '';
  # };

  virtualisation.docker.enable = true;
}
