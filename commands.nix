# One-off repo commands, run with `dev` inside `nix develop` (nargs).
{ pkgs, command, namespace, ... }:
{
  lific = namespace {
    bootstrap =
      command "bootstrap"
        { description = "create Lific's first admin (run on thicc-server)"; }
        ''exec ${pkgs.callPackage ./hosts/thicc-server/lific-bootstrap.nix { }}/bin/lific-bootstrap'';
  };
}
