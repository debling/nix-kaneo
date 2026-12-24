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
  # Only fetch platform-specific optional deps for this flake's target
  # platforms (x86_64-linux and aarch64-linux, glibc), overriding
  # fetchPnpmDeps's default to skip unused darwin/win32/musl/exotic-arch
  # binaries while keeping a single hash.
  prePnpmInstall = ''
    export pnpm_config_force_ignores_platform=false
  '';
  pnpmInstallFlags = [
    "--os=linux"
    "--cpu=x64"
    "--cpu=arm64"
    "--libc=glibc"
  ];
  # Only the importers kaneo-api/kaneo-web build from. A missing member
  # fails the api/web builds loudly (ERR_PNPM_NO_OFFLINE_TARBALL) — add
  # it here, consumer pnpmWorkspaces, and regen the hash.
  pnpmWorkspaces = [
    "kaneo" # root: dotenv-mono, prod dep of the api runtime tree
    "@kaneo/api"
    "@kaneo/web"
    "@kaneo/email"
    "@kaneo/permissions"
    "@kaneo/importers"
    "@kaneo/mcp"
    "@kaneo/editor" # web devDep, built via vp dependsOn
    "@kaneo/libs"
    "@kaneo/typescript-config"
  ];
  hash = "sha256-rcSTuRSK81jM4Pgql7vyaR8RhQs55LFQxFCZXVz0DAU=";
}
