{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  versionCheckHook,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "antigravity-cli";
  inherit (finalAttrs.passthru.sources) version;

  strictDeps = true;
  __structuredAttrs = true;

  src =
    let
      inherit (stdenvNoCC.hostPlatform) system libc;
    in
    fetchurl (
      finalAttrs.passthru.sources.platforms.${system}.${libc}
        or (throw "Unsupported platform: ${system} with ${libc}")
    );

  sourceRoot = ".";

  nativeBuildInputs = [
    makeWrapper
  ]
  ++ lib.optionals stdenvNoCC.hostPlatform.isElf [ autoPatchelfHook ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 antigravity $out/bin/agy
    wrapProgram $out/bin/agy --set-default AGY_CLI_DISABLE_AUTO_UPDATE true

    runHook postInstall
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  passthru = {
    sources = lib.importJSON ./sources.json;
    updateScript = ./update.sh;
  };

  meta = {
    description = "Google's Go-based terminal user interface (TUI) agent client";
    homepage = "https://antigravity.google";
    changelog = "https://antigravity.google/changelog";
    license = lib.licenses.unfree;
    platforms = lib.attrNames finalAttrs.passthru.sources.platforms;
    mainProgram = "agy";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
