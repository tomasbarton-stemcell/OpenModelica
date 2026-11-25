# Using the Nix flake

This flake builds OpenModelica from this checkout and provides a development
shell with all build dependencies. It supports `x86_64-linux` and
`aarch64-linux`.

The flake builds the compiler (`omc`), the C and C++ simulation runtimes, and
the Qt clients: OMEdit, OMPlot, OMShell and OMNotebook. OMSimulator, OMSens_Qt
and OMOptim are disabled.

## Requirements

- Nix with flakes enabled.
- Network access on the first build. It fetches nixpkgs, the pinned submodule
  sources, the Rust crates and the MUMPS sources.
- Several GB of disk space. The first build compiles the bundled third-party
  libraries, including SuiteSparse, SUNDIALS, Ipopt and MUMPS.

## Build and run

From the repository root:

```sh
# Build everything (compiler, runtimes and GUI clients).
nix build .#default

# Run the compiler.
nix run .#omc -- --help
nix run .#omc -- script.mos

# Run OMEdit. This needs a graphical session.
nix run .#omedit -- model.mo
```

`nix build` creates a `result` symlink:

```sh
./result/bin/omc --help
./result/bin/OMEdit
```

The `omc`, `OMEdit`, `OMShell`, `OMShell-terminal` and `OMNotebook`
executables are wrapped with GCC, g++, gfortran, make, binutils, pkg-config and
the runtime library paths. This is required because the GUI clients embed the
compiler and build simulations in-process. Simulate from OMEdit or OMShell the
same way as from `omc`.

You do not need to initialize the git submodules for `nix build` or `nix run`.
The flake pins them as flake inputs. `nix develop` does need them, because it
builds from the working tree.

To install the result in your profile:

```sh
nix profile install .#default
```

## Development shell

```sh
git submodule update --init --recursive
nix develop
```

The shell contains CMake, Ninja, GCC, gfortran, Rust, a JDK, Qt 6, BLAS/LAPACK,
ccache and the other dependencies from `OMCompiler/README.Linux.md`.

Build in place:

```sh
cmake -S . -B build_cmake -DCMAKE_BUILD_TYPE=Release \
  -DOM_ENABLE_OMSIMULATOR=OFF -DOM_ENABLE_OMSENS_QT=OFF \
  -DOM_OMEDIT_BUNDLE_LANGUAGE_SERVER=OFF
cmake --build build_cmake --target install --parallel "$(nproc)"
./build_cmake/install_cmake/bin/omc --help
```

`OM_OMEDIT_BUNDLE_LANGUAGE_SERVER=OFF` stops CMake from downloading the Modelica
language server during configuration. Leave it out if you have network access
and want OMEdit's bundled language server.

The development shell uses ccache by default. To disable it, add
`-DOM_USE_CCACHE=OFF` to the CMake command.

The in-tree install under `build_cmake/install_cmake` is not wrapped. Run its
binaries inside `nix develop`, where the compiler and library paths are set,
or use `nix run`/`nix build` for a self-contained install.

## Run a simulation

```sh
cat > hello.mos <<'EOF'
loadString("
model M
  Real x(start = 1, fixed = true);
equation
  der(x) = -x;
end M;
"); getErrorString();
simulate(M, stopTime = 1); getErrorString();
EOF

nix run .#omc -- hello.mos
```

`omc` is wrapped with a C compiler, `make` and the required library paths, so
the generated C code can be compiled and run outside of a Nix shell.

## Modelica libraries

The flake does not download Modelica libraries. Install them with the package
manager from an `omc` session:

```modelica
installPackage(Modelica, "4.1.0"); getErrorString();
```

Libraries are installed under `$HOME/.openmodelica/libraries`. To use a
different location, set `OPENMODELICALIBRARY`.

## Use as a NixOS system package

Add the checkout as a flake input and install the package:

```nix
{
  inputs.openmodelica.url = "git+file:///home/you/src/OpenModelica";

  outputs = { self, nixpkgs, openmodelica, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ({ pkgs, ... }: {
          environment.systemPackages = [
            openmodelica.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
      ];
    };
  };
}
```

Use `github:OpenModelica/OpenModelica` instead of the `git+file` URL if the
flake is available from GitHub and you want the pushed revision.

Commit `flake.nix` and `flake.lock` before you use a `git+file` input. Nix only
copies tracked files from a git checkout, so an uncommitted flake is not
visible to the consumer.

## Updating

Update nixpkgs:

```sh
nix flake update nixpkgs
```

The submodule revisions are copied from the superproject's gitlinks into
`flake.nix`. When a submodule pointer changes, update the matching `*.url` entry
to the new commit and run `nix flake lock`:

```sh
git submodule update --init --recursive
git submodule status --recursive
nix flake lock
```

The inputs that need to match the build are `thirdParty`, `suitesparse`,
`sundials`, `colpack`, `moo`, `mooFmt`, `mooIpopt`, `ipopt`, `fmilibrary`,
`bomc` and `crmlDiagram`.

## Known limitations

- `omc --version` reports `unknown-cmake`. The Nix source has no `.git`
  directory or `OMVERSION.txt`, so the version cannot be derived.
- The flake builds from the tracked files of this checkout. Uncommitted changes
  to tracked files are included; untracked files are not.
- Submodules are taken from the pinned inputs, not from your working tree.
- OMSimulator, OMSens_Qt and OMOptim are not built.
- The GUI language server is not bundled. OMEdit can download one at runtime,
  or you can build with the default CMake settings in a development shell.
