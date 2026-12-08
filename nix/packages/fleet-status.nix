{
  pkgs,
}:

pkgs.stdenvNoCC.mkDerivation {
  pname = "fleet-status";
  version = "0.1.0";
  src = ../../status;
  dontUnpack = true;
  buildInputs = [ pkgs.python3 ];
  installPhase = ''
    install -Dm755 "$src" "$out/bin/fleet-status"
  '';
  meta.mainProgram = "fleet-status";
}
