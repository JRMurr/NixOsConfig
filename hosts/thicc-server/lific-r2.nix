# Lific database backups (lific-backup.nix) to Cloudflare R2, bucket
# thicc-backups. The token only has Object Read & Write on that bucket.
{ config, inputs, ... }:
let
  secretNames = [
    "R2_ACCESS_KEY_ID"
    "R2_SECRET_ACCESS_KEY"
    "R2_S3_BACKUP_URL"
  ];
in
{
  imports = [ ./lific-backup.nix ];

  # Read by systemd as root via LoadCredential, so the default root owner works.
  age.secrets = builtins.listToAttrs (
    map (name: {
      inherit name;
      value.file = "${inputs.secrets}/secrets/${name}.age";
    }) secretNames
  );

  lificBackup = {
    replica = {
      type = "s3";
      bucket = "thicc-backups";
      path = "lific";
      region = "auto";
      endpoint = "$R2_S3_BACKUP_URL";
      access-key-id = "$R2_ACCESS_KEY_ID";
      secret-access-key = "$R2_SECRET_ACCESS_KEY";
    };
    credentials = builtins.listToAttrs (
      map (name: {
        inherit name;
        value = config.age.secrets.${name}.path;
      }) secretNames
    );
  };
}
