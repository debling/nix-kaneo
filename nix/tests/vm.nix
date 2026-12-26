# Runnable demo VM: `nix run .#demo-vm`
{
  modulesPath,
  ...
}:
{
  imports = [
    (modulesPath + "/virtualisation/qemu-vm.nix")
    ./kaneo-config.nix
  ];

  virtualisation = {
    memorySize = 3072;
    diskSize = 8192;
    graphics = false;
    forwardPorts = [
      {
        from = "host";
        host.port = 8080;
        guest.port = 8080;
      }
      {
        from = "host";
        host.port = 2222;
        guest.port = 22;
      }
    ];
  };

  networking.firewall.allowedTCPPorts = [
    8080
    22
  ];
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true;
  };

  users.users.demo = {
    isNormalUser = true;
    initialPassword = "demo";
  };

  system.stateVersion = "26.11";
}
