# ssnpkgs

Personal Nix packages flake tracking `nixos-unstable` for `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`.

## Repository layout

Packages live under `pkgs/by-name/<shard>/<name>/package.nix` following the nixpkgs RFC 140 convention, where `<shard>` is the lowercased first two characters of `<name>` (for example, `pkgs/by-name/pe/perfetto/package.nix`). Runnable packages should set `meta.mainProgram` so they are automatically exposed under `apps` for `nix run`.

## Running directly

Run any package directly without installing it:

```sh
nix run github:ssoudan/ssnpkgs#<pkg>
```

Or locally from a checkout:

```sh
nix run .#<pkg>
```

## Packages

- **`antigravity-cli`** (unfree): Google's Go-based terminal user interface (TUI) agent client (`agy`), tracking Google's release bucket ahead of `nixpkgs`:
  ```sh
  nix run github:ssoudan/ssnpkgs#antigravity-cli -- --version
  ```
- **`perfetto-ui`**: Self-hosted Perfetto trace viewer UI and local server, paired with `trace_processor_shell` in HTTP RPC accelerator mode:
  ```sh
  nix run github:ssoudan/ssnpkgs#perfetto-ui
  nix run github:ssoudan/ssnpkgs#perfetto-ui -- path/to/trace.pftrace
  nix run github:ssoudan/ssnpkgs#perfetto-ui -- --host 0.0.0.0 --port 10000
  nix run github:ssoudan/ssnpkgs#perfetto-ui -- --no-rpc
  ```
- **`perfetto-with-ui`**: Full Perfetto suite (`perfetto`, `traced`, `traced_probes`, `trace_processor_shell`, `tracebox`, `traceconv`) bundled with `perfetto-ui`:
  ```sh
  nix run github:ssoudan/ssnpkgs#perfetto-with-ui
  nix shell github:ssoudan/ssnpkgs#perfetto-with-ui
  ```

## Consuming from another flake

Add `ssnpkgs` as a flake input and follow your `nixpkgs`:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    ssnpkgs = {
      url = "github:ssoudan/ssnpkgs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}
```

Then either reference packages directly via `ssnpkgs.packages.${system}.<pkg>` or apply `ssnpkgs.overlays.default` (or just `ssnpkgs.overlays.antigravity-cli` to override only `antigravity-cli`):

```nix
nixpkgs.overlays = [ ssnpkgs.overlays.default ];
# Or only the antigravity-cli override:
# nixpkgs.overlays = [ ssnpkgs.overlays.antigravity-cli ];
```

Note that `overlays.antigravity-cli` (also included in `overlays.default`) only overrides `pkgs.antigravity-cli` when `ssnpkgs` provides a newer version than upstream `nixpkgs`, and respects the consuming flake's `allowUnfree` configuration.

## Common commands

```sh
nix build .#<pkg>                              # Build a package
nix flake check                                # Run formatting, statix, and deadnix checks
nix fmt                                        # Format Nix files with nixfmt
nix develop                                    # Enter packaging devShell (curl, deadnix, jq, nix-update, nixfmt, statix)
nix-update <pkg>                               # Update a package version and hashes
./pkgs/by-name/an/antigravity-cli/update.sh    # Update antigravity-cli (accepts optional version; run inside nix develop)
```
