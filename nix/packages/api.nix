{
  lib,
  stdenvNoCC,
  nodejs-slim_24,
  pnpm_12,
  pnpmConfigHook,
  makeWrapper,
  version,
  kaneo,
  kaneo-pnpm-deps,
}:
stdenvNoCC.mkDerivation {
  pname = "kaneo-api";
  inherit version;
  src = kaneo;
  pnpmDeps = kaneo-pnpm-deps;
  pnpmWorkspaces = [
    "@kaneo/api"
    "@kaneo/email"
    "@kaneo/permissions"
    "@kaneo/importers"
    "@kaneo/mcp"
  ];

  nativeBuildInputs = [
    nodejs-slim_24
    pnpm_12
    pnpmConfigHook
    makeWrapper
  ];

  env = {
    NODE_OPTIONS = "--max-old-space-size=8192";
    # kaneo-pnpm-deps is already FOD-verified; skip redundant re-hashing.
    pnpm_config_verify_store_integrity = "false";
  };

  # Runtime tree is JS plus empty-RPATH .node addons; fixup walks ~33k files
  # for no gain (~28s). Broken symlinks are pruned below.
  dontFixup = true;

  # Upstream binds all interfaces with no HOST env; bind loopback behind nginx.
  postPatch = ''
    substituteInPlace apps/api/src/index.ts \
      --replace-fail '      port,' '      port, hostname: "127.0.0.1",'
  '';

  buildPhase = ''
    runHook preBuild
    ( cd apps/api && pnpm build )
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    R=$out/lib/kaneo-api
    mkdir -p "$R"
    cp -r --parents \
      package.json pnpm-workspace.yaml pnpm-lock.yaml patches \
      apps/api/{package.json,dist,drizzle} \
      packages/{email,permissions,importers,mcp}/{package.json,dist} \
      "$R/"

    # Fresh offline prod install avoids shipping dev deps from the build tree.
    # Omit --frozen-lockfile because unused workspace members aren't copied.
    # Include root "kaneo" for the externalized dotenv-mono dependency.
    ( cd "$R" && env HUSKY=0 NODE_ENV=production CI=true \
        pnpm install --prod --offline --ignore-scripts \
        --no-optional --filter=kaneo --filter=@kaneo/api... )

    # Drop install bookkeeping containing sandbox paths and timestamps.
    rm -f "$R/pnpm-workspace.yaml" "$R/pnpm-lock.yaml"
    find "$R" \( -name '.modules.yaml' \
               -o -name 'lock.yaml' -path '*/.pnpm/*' \
               -o -name '.pnpm-workspace-state*' \) -exec rm -rf {} +
    find "$R" -xtype l -delete

    # Smoke-check runtime module layout (mirrors upstream Dockerfile).
    ( cd "$R/apps/api" && node -e "
      const fs = require('fs');
      for (const m of ['bcryptjs','hono','pg','drizzle-orm','better-auth','ioredis','valibot','octokit','@modelcontextprotocol/sdk'])
        fs.accessSync('node_modules/' + m + '/package.json');
      for (const m of ['email','permissions','importers'])
        fs.accessSync('node_modules/@kaneo/' + m + '/dist/index.js');
      fs.accessSync(process.argv[1] + '/node_modules/dotenv-mono/package.json');
    " "$R" )

    makeWrapper ${lib.getExe nodejs-slim_24} $out/bin/kaneo-api \
      --set-default NODE_ENV production \
      --add-flags "$out/lib/kaneo-api/apps/api/dist/index.js"

    runHook postInstall
  '';

  meta = {
    description = "Kaneo API server (Hono + better-auth + drizzle/postgres)";
    homepage = "https://kaneo.app";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "kaneo-api";
  };
}
