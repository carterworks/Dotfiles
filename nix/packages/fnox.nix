# nixpkgs still ships fnox 1.42.1, which cannot read age's post-quantum
# identities; fnox 1.52.0 added them. Once nixpkgs catches up this passes its
# fnox through, and the file can go.
{
  fetchFromGitHub,
  fnox,
  git,
  lib,
  rustPlatform,
}:

if lib.versionAtLeast fnox.version "1.53.0" then
  fnox
else
  fnox.overrideAttrs (
    finalAttrs: previous: {
      version = "1.53.0";
      src = fetchFromGitHub {
        owner = "jdx";
        repo = "fnox";
        tag = "v${finalAttrs.version}";
        hash = "sha256-q3r+4YVr3bCklGmeytoWRtbecaUEyeSN6agc1Zy1Y8A=";
      };
      cargoDeps = rustPlatform.fetchCargoVendor {
        inherit (finalAttrs) pname version src;
        hash = "sha256-SkVa/kg3j5uRJZoF06zftAuE6VPlQ+JeUqQ39VnAGcY=";
      };
      # `fnox scan`'s tests, new since 1.42.1, run git.
      nativeCheckInputs = previous.nativeCheckInputs ++ [ git ];
    }
  )
