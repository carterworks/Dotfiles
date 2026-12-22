{ self, nixpkgs }:

let
  source = self.outPath;
  pkgs = nixpkgs.legacyPackages.x86_64-linux;
  run =
    name: nativeBuildInputs: script:
    pkgs.runCommandLocal name { inherit nativeBuildInputs; } ''
      cd ${source}
      ${script}
      touch "$out"
    '';
in
{
  x86_64-linux = {
    lint = run "lint" [ pkgs.python3 ] "python3 -I lint";
    nixfmt = run "nixfmt" [ pkgs.nixfmt ] "find . -name '*.nix' -exec nixfmt --check {} +";
    shellcheck =
      run "shellcheck"
        [
          pkgs.shellcheck
        ]
        "shellcheck --severity=warning install update infra/*/tofu .github/advance-release .github/nix-setup";
    secrets-encrypted = run "secrets-encrypted" [
      pkgs.python3
    ] "python3 -I nix/tests/secrets-encrypted.py .";
    tofu-protected = run "tofu-protected" [ pkgs.python3 ] "python3 -I nix/tests/tofu-protected.py .";
    actions-lock = run "actions-lock" [ pkgs.gh-actions-lock ] ''
      cp -r .github "$TMPDIR" && cd "$TMPDIR"
      HOME=$TMPDIR gh-actions-lock --verify-local --fail-on-warning
    '';
    eltoro-egress = pkgs.testers.runNixOSTest ./tests/eltoro-egress.nix;
    jellyfin-public =
      (pkgs.extend (_: _: { inherit (self.packages.x86_64-linux) fnox; })).testers.runNixOSTest
        ./tests/jellyfin-public.nix;
  };
}
