# Kaneo web (React/Vite/Tailwind static SPA) — reproduces the `web-builder`
# stage of upstream Dockerfile.kaneo: build packages/permissions, then
# apps/web, delete the .map files, ship the dist tree plus upstream's
# env.sh/env.awk substitution scripts (the module runs them at build time
# and serves the result straight from the store).
{
  lib,
  stdenvNoCC,
  nodejs-slim_24,
  pnpm_12,
  pnpmConfigHook,
  version,
  kaneo,
  kaneo-pnpm-deps,
}:
stdenvNoCC.mkDerivation {
  pname = "kaneo-web";
  inherit version;
  src = kaneo;
  pnpmDeps = kaneo-pnpm-deps;
  # Configure installs only these importers' dev trees.
  pnpmWorkspaces = [
    "@kaneo/web"
    "@kaneo/permissions"
    "@kaneo/editor"
    "@kaneo/libs"
  ];

  nativeBuildInputs = [
    nodejs-slim_24
    pnpm_12
    pnpmConfigHook
  ];

  env = {
    NODE_OPTIONS = "--max-old-space-size=8192";
    # Nix already verified kaneo-pnpm-deps's FOD SHA-256; skip pnpm's
    # redundant per-file store integrity re-hashing during offline installs.
    pnpm_config_verify_store_integrity = "false";
  };

  buildPhase = ''
    runHook preBuild
    echo "Building apps/web"
    ( cd apps/web && pnpm build )
    find apps/web/dist -type f -name '*.map' -delete
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/kaneo/web $out/share/kaneo/web-env
    cp -r apps/web/dist/. $out/share/kaneo/web/
    install -Dm0755 apps/web/env.sh $out/share/kaneo/web-env/env.sh
    install -Dm0644 apps/web/env.awk $out/share/kaneo/web-env/env.awk
    runHook postInstall
  '';

  meta = {
    description = "Kaneo web frontend (static Vite SPA)";
    homepage = "https://kaneo.app";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
