{ lib, stdenvNoCC, bash }:

let
  # the version is written in one place: the VERSION="..." line at the top of e
  line = lib.findFirst (lib.hasPrefix "VERSION=") "VERSION=\"0\"" (lib.splitString "\n" (builtins.readFile ./e));
in
stdenvNoCC.mkDerivation {
  pname = "e-ultra";
  version = lib.removeSuffix "\"" (lib.removePrefix "VERSION=\"" line);
  src = lib.cleanSource ./.;

  buildInputs = [ bash ];
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -d $out/bin $out/share/e-ultra/lib/lang $out/share/e-ultra/lib/cepro
    install -m755 e $out/share/e-ultra/e
    install -m644 lib/*.sh $out/share/e-ultra/lib/
    install -m644 lib/lang/*.sh $out/share/e-ultra/lib/lang/
    install -m644 lib/cepro/*.py lib/cepro/*.png $out/share/e-ultra/lib/cepro/
    ln -s $out/share/e-ultra/e $out/bin/e
    runHook postInstall
  '';

  meta = {
    description = "Type English, get Linux: say what you want and e finds the command";
    homepage = "https://github.com/kalshux/e-ultra-";
    license = lib.licenses.mit;
    mainProgram = "e";
    platforms = lib.platforms.linux;
  };
}
