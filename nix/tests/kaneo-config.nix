# Shared services.kaneo configuration for demo-vm and kaneo-vm-test.
{
  lib,
  pkgs,
  ...
}:
{
  services.kaneo = {
    enable = true;
    publicUri = "http://localhost:8080";
    environment = {
      DATABASE_URL = "postgresql://kaneo@127.0.0.1:5432/kaneo";
      AUTH_SECRET = "demo-only-32b78c31d9ac4f0dbf7f86b2a1d2f7ba-use-sops-nix-in-prod";
    };
  };

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_16;
    ensureDatabases = [ "kaneo" ];
    ensureUsers = [
      {
        name = "kaneo";
        ensureDBOwnership = true;
      }
    ];
    # Must precede the default auth rules.
    authentication = lib.mkBefore ''
      host kaneo kaneo 127.0.0.1/32 trust
    '';
  };
}
