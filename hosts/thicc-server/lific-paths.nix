# Shared by the service (lific.nix), its bootstrap script and the VM test.
rec {
  stateDir = "/var/lib/lific";
  dbPath = "${stateDir}/lific.db";
  configPath = "${stateDir}/lific.toml";

  # Read by the service on first start only, to create the admin.
  bootstrapEnv = "/var/lib/lific-bootstrap.env";
}
