{ pkgs, config, ... }:
{
  # TODO: move this into homemanger
  # https://github.com/nix-community/nix-direnv
  nix.extraOptions = ''
    keep-outputs = true
    keep-derivations = true
  '';
  environment.systemPackages = with pkgs; [
    flyctl
    docker-compose
    # TODO: back to plain python3 once nixos-unstable can build its docs (nixpkgs#607229)
    (python3 // { doc = null; })
    rustup
    # nix stuff
    nixfmt
    # rnix-lsp # nix lang server
    statix # linter

    (sqlite.override { interactive = true; })

    time
  ];
  programs.java.enable = true;
}
