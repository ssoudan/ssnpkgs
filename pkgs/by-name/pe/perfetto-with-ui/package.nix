{
  lib,
  perfetto,
  perfetto-ui,
  symlinkJoin,
}:

symlinkJoin {
  pname = "perfetto-with-ui";
  inherit (perfetto-ui) version;

  paths = [
    perfetto
    perfetto.tools
    perfetto-ui
  ];

  passthru = {
    inherit perfetto perfetto-ui;
    inherit (perfetto-ui) uiDir;
  };

  meta = {
    description = "Perfetto tracing suite bundled with tools and self-hosted UI server";
    homepage = "https://perfetto.dev/";
    changelog = perfetto-ui.meta.changelog;
    license = lib.licenses.asl20;
    mainProgram = "perfetto-ui";
    platforms = lib.platforms.unix;
  };
}
