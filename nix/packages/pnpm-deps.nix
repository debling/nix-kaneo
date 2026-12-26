{
  fetchPnpmDeps,
  pnpm_12,
  kaneo,
}:
fetchPnpmDeps {
  pname = "kaneo-pnpm-deps";
  src = kaneo;
  pnpm = pnpm_12;
  fetcherVersion = 5;
  # Fetch optional binaries only for this flake's targets with a single hash.
  prePnpmInstall = ''
    export pnpm_config_force_ignores_platform=false
  '';
  pnpmInstallFlags = [
    "--os=linux"
    "--cpu=x64"
    "--cpu=arm64"
    "--libc=glibc"
  ];
  # Subset of workspace importers needed by kaneo-api and kaneo-web.
  pnpmWorkspaces = [
    "kaneo" # root: dotenv-mono
    "@kaneo/api"
    "@kaneo/web"
    "@kaneo/email"
    "@kaneo/permissions"
    "@kaneo/importers"
    "@kaneo/mcp"
    "@kaneo/editor"
    "@kaneo/libs"
    "@kaneo/typescript-config"
  ];
  hash = "sha256-rcSTuRSK81jM4Pgql7vyaR8RhQs55LFQxFCZXVz0DAU=";
}
