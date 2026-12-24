{
  writeShellApplication,
  coreutils,
  git,
  gnugrep,
  gnused,
}:
writeShellApplication {
  name = "kaneo-update";
  runtimeInputs = [
    coreutils
    git
    gnugrep
    gnused
  ];
  text = ''
    die() {
      echo "error: $*" >&2
      exit 1
    }

    root=$(git rev-parse --show-toplevel 2>/dev/null) || die "run inside a git checkout of nix-kaneo"
    cd "$root"
    [[ -f flake.nix && -f nix/packages/pnpm-deps.nix ]] || die "not a nix-kaneo checkout"
    (( $# <= 1 )) || die "usage: kaneo-update [vX.Y.Z]"

    if (( $# == 1 )); then
      tag="v''${1#v}"
      [[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "invalid release tag '$1' (expected vX.Y.Z)"
    else
      tag=$(
        git ls-remote --sort=version:refname --refs --tags \
          https://github.com/usekaneo/kaneo 'v[0-9]*' \
          | sed -nE 's,^.*refs/tags/(v[0-9]+\.[0-9]+\.[0-9]+)$,\1,p' \
          | tail -n1
      )
      [[ -n $tag ]] || die "could not determine latest kaneo release tag"
    fi

    cur=$(sed -nE '/github:usekaneo\/kaneo\//{s,.*github:usekaneo/kaneo/(v[^"]+)".*,\1,p;q;}' flake.nix)
    [[ -n $cur ]] || die "kaneo.url pin not found in flake.nix"

    if [[ $tag != "$cur" ]]; then
      echo "==> Updating kaneo: $cur -> $tag"
      sed -i -E "s,(github:usekaneo/kaneo/)[^\"]+\",\1$tag\"," flake.nix
      grep -qF "\"github:usekaneo/kaneo/$tag\"" flake.nix || die "failed to update flake.nix"
      nix flake update kaneo
    else
      echo "==> kaneo already pinned to $tag"
    fi

    echo "==> Checking kaneo-pnpm-deps hash"
    log=$(mktemp)
    trap 'rm -f "$log"' EXIT
    if ! nix build --no-link .#kaneo-pnpm-deps 2>&1 | tee "$log"; then
      hash=$(sed -nE 's,.*got:[[:space:]]*(sha256-[A-Za-z0-9+/=]+).*,\1,p' "$log" | tail -n1)
      [[ -n $hash ]] || die "kaneo-pnpm-deps failed without a hash mismatch"
      sed -i -E "s,^([[:space:]]*hash[[:space:]]*=[[:space:]]*)(lib\.fakeHash|\"sha256-[^\"]*\"),\1\"$hash\"," nix/packages/pnpm-deps.nix
      grep -qF "\"$hash\"" nix/packages/pnpm-deps.nix || die "failed to update nix/packages/pnpm-deps.nix"
      echo "==> Updated kaneo-pnpm-deps hash -> $hash"
    fi

    echo "==> Building kaneo-api and kaneo-web"
    nix build --no-link .#kaneo-api .#kaneo-web
    echo "==> Done. Review with 'git diff' and run: nix build --no-link .#checks.x86_64-linux.kaneo-vm-test"
  '';
  meta = {
    description = "Bump Kaneo release pin, lockfile, and pnpm-deps hash";
    mainProgram = "kaneo-update";
  };
}
