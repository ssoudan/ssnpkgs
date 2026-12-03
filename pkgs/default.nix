{ pkgs }:
let
  inherit (pkgs) lib;
  baseDir = ./by-name;

  shardDirs =
    if builtins.pathExists baseDir then
      lib.filterAttrs (_: type: type == "directory") (builtins.readDir baseDir)
    else
      { };

  packageFiles = lib.concatMapAttrs (
    shard: _:
    let
      shardPath = baseDir + "/${shard}";
      entries = lib.filterAttrs (_: type: type == "directory") (builtins.readDir shardPath);
    in
    lib.mapAttrs (
      name: _:
      let
        expectedShard = lib.toLower (builtins.substring 0 2 name);
        pkgFile = shardPath + "/${name}/package.nix";
      in
      assert lib.assertMsg (
        shard == expectedShard
      ) "pkgs/by-name/${shard}/${name}: package '${name}' must be placed under shard '${expectedShard}'";
      assert lib.assertMsg (builtins.pathExists pkgFile)
        "pkgs/by-name/${shard}/${name}: missing package.nix";
      pkgFile
    ) entries
  ) shardDirs;

  callPackage = lib.callPackageWith (pkgs // packages);
  packages = lib.mapAttrs (_: file: callPackage file { }) packageFiles;
in
packages
