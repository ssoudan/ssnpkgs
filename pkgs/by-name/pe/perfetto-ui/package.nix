{
  lib,
  stdenvNoCC,
  fetchurl,
  nix-update-script,
  perfetto,
  python3,
  unzip,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "perfetto-ui";
  version = "59.1";

  src = fetchurl {
    url = "https://github.com/google/perfetto/releases/download/v${finalAttrs.version}/perfetto-ui.zip";
    hash = "sha256-30Qz9djZjSxJAkmHCUTIGf+FIG9h5V5Zg7vMIzjIOQQ=";
  };

  dontUnpack = true;
  dontBuild = true;

  nativeBuildInputs = [ unzip ];

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/share/perfetto-ui" "$out/bin"
    unzip -q "$src" -d "$out/share/perfetto-ui"

    substitute ${./perfetto-ui.py} "$out/bin/perfetto-ui" \
      --replace-fail '@python3@' '${lib.getExe python3}' \
      --replace-fail '@version@' '${finalAttrs.version}' \
      --replace-fail '@uiDir@' "$out/share/perfetto-ui" \
      --replace-fail '@traceProcessorShell@' '${perfetto.tools}/bin/trace_processor_shell'
    chmod +x "$out/bin/perfetto-ui"

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ python3 ];
  installCheckPhase = ''
    runHook preInstallCheck

    test -f "$out/share/perfetto-ui/index.html"
    test -f "$out/share/perfetto-ui/service_worker.js"
    python3 -B -c "import py_compile, sys; py_compile.compile(sys.argv[1], cfile=sys.argv[2], doraise=True)" \
      "$out/bin/perfetto-ui" "$TMPDIR/perfetto-ui.pyc"
    "$out/bin/perfetto-ui" --version | grep -F "perfetto-ui ${finalAttrs.version}"
    test "$("$out/bin/perfetto-ui" --print-ui-dir)" = "$out/share/perfetto-ui"
    "$out/bin/perfetto-ui" --help >/dev/null

    runHook postInstallCheck
  '';

  passthru = {
    uiDir = "${finalAttrs.finalPackage}/share/perfetto-ui";
    updateScript = nix-update-script { };
  };

  meta = {
    description = "Self-hosted Perfetto trace viewer UI and local server";
    homepage = "https://perfetto.dev/";
    changelog = "https://github.com/google/perfetto/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.asl20;
    mainProgram = "perfetto-ui";
    platforms = lib.platforms.unix;
  };
})
