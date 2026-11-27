{
  description = "OpenModelica modeling and simulation environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # `inputs.self.submodules = true` cannot be used here: for a local
    # git+file flake Nix resolves the relative submodule URLs in .gitmodules
    # against the checkout path, not against the GitHub origin. Pin the
    # submodule trees instead and copy them in below.
    thirdParty.url = "github:OpenModelica/OMCompiler-3rdParty/9f2ffadc22c8420315b65ce28a66b0114d7797d4";
    thirdParty.flake = false;
    suitesparse.url = "github:DrTimothyAldenDavis/SuiteSparse/42151688813c45846a597edcb601435a0e38f3dd";
    suitesparse.flake = false;
    sundials.url = "github:llnl/sundials/aedc088437064dd55b35c000145f7f5db6ee49e3";
    sundials.flake = false;
    colpack.url = "github:OpenModelica/ColPack/9aae69537d8364181e6417cfccbf21bc3a6295fe";
    colpack.flake = false;
    moo.url = "github:AMIT-HSBI/MOO/55f700d0f09f1b04856ace7d5bfd95c2a7086083";
    moo.flake = false;
    mooFmt.url = "github:fmtlib/fmt/0d145936ece2ccebb98a3a39ae04a5c81d24bc99";
    mooFmt.flake = false;
    mooIpopt.url = "github:linuslangenkamp/Ipopt.cmake/13f9b51bfcd76af0d217055bb5ae77a06b7f76ae";
    mooIpopt.flake = false;
    ipopt.url = "github:coin-or/Ipopt/2695946fa79d2e84f3034e065e788933a81466eb";
    ipopt.flake = false;
    fmilibrary.url = "github:OpenModelica/fmi-library/83a79653347c5c2602f586e45dd1c380205323ad";
    fmilibrary.flake = false;
    bomc.url = "github:OpenModelica/OMBootstrapping/d9c3f36de77dc016f433875ef5614efbe765cc83";
    bomc.flake = false;
    crmlDiagram.url = "github:OpenModelica/CRML-diagram/c37665ed5f58a03020e3106808df0d52585cb03b";
    crmlDiagram.flake = false;
  };

  outputs =
    {
      self,
      nixpkgs,
      thirdParty,
      suitesparse,
      sundials,
      colpack,
      moo,
      mooFmt,
      mooIpopt,
      ipopt,
      fmilibrary,
      bomc,
      crmlDiagram,
    }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system} system);

      qtDeps =
        pkgs: with pkgs.qt6; [
          qtbase
          qtsvg
          qt5compat
          qtdeclarative
          qtquick3d
          qtwebengine
          qthttpserver
          qttools
          qtwayland
        ];

      runtimeLibs =
        pkgs: with pkgs; [
          blas
          lapack
          curl
          zlib
          expat
          minizip
          readline
          ncurses
          gettext
          libuuid
          stdenv.cc.cc.lib
        ];

      nativeBuildInputs =
        pkgs: with pkgs; [
          cmake
          ninja
          pkg-config
          gfortran
          jdk
          python3
          flex
          bison
          autoconf
          automake
          libtool
          rustc
          cargo
          makeWrapper
          qt6.wrapQtAppsHook
        ];

      buildInputs =
        pkgs:
        runtimeLibs pkgs
        ++ (qtDeps pkgs)
        ++ (with pkgs; [
          libGL
          libGLU
        ]);

      mkOpenModelica =
        pkgs:
        let
          runtimeCargoDeps = pkgs.rustPlatform.importCargoLock {
            lockFile = ./OMCompiler/SimulationRuntime/rust/Cargo.lock;
          };
          compilerCargoDeps = pkgs.rustPlatform.importCargoLock {
            lockFile = ./OMCompiler/Compiler/runtime/rust/Cargo.lock;
          };
          cargoVendor = pkgs.runCommand "openmodelica-cargo-vendor" { } ''
            mkdir -p $out
            for dir in ${runtimeCargoDeps}/* ${compilerCargoDeps}/*; do
              name=$(basename "$dir")
              if [ ! -e "$out/$name" ]; then
                ln -s "$dir" "$out/$name"
              fi
            done
          '';
          mumps = pkgs.fetchurl {
            url = "https://mumps-solver.org/MUMPS_5.8.1.tar.gz";
            hash = "sha256-6RttzZNZejTA1DO4Ys8wODXh6gXxKvBzsGwy9lLz7dg=";
          };
          simulationLibs = runtimeLibs pkgs ++ [ pkgs.gfortran.cc.lib ];
          simulationPath = lib.makeBinPath (
            with pkgs;
            [
              stdenv.cc
              gfortran
              binutils
              gnumake
              pkg-config
              coreutils
              findutils
              diffutils
              gnused
              gnugrep
              gawk
              gnutar
              gzip
              which
              bash
            ]
          );
          simulationLibPath = lib.makeLibraryPath simulationLibs;
          simulationPkgConfigPath = lib.makeSearchPath "lib/pkgconfig" simulationLibs;
          simulationLdFlags = lib.concatMapStringsSep " " (p: "-L${lib.getLib p}/lib") simulationLibs;
        in
        pkgs.stdenv.mkDerivation {
          pname = "openmodelica";
          version = "unstable";

          src = self;

          # Replace the empty submodule directories in the flake source with the
          # pinned trees from the flake inputs. Ipopt.cmake downloads MUMPS at
          # configure time; provide the sources instead so the build stays offline.
          postUnpack = ''
            (
            cd "$sourceRoot"
            rm -rf OMCompiler/3rdParty OMCompiler/Compiler/boot/bomc \
              OMEdit/OMEditLIB/Resources/crml-diagram
            cp -r ${thirdParty} OMCompiler/3rdParty
            chmod -R u+w OMCompiler/3rdParty
            rm -rf OMCompiler/3rdParty/{SuiteSparse,sundials,ColPack-src,moo,fmi-library}
            cp -r ${suitesparse} OMCompiler/3rdParty/SuiteSparse
            cp -r ${sundials} OMCompiler/3rdParty/sundials
            cp -r ${colpack} OMCompiler/3rdParty/ColPack-src
            cp -r ${moo} OMCompiler/3rdParty/moo
            chmod -R u+w OMCompiler/3rdParty/moo
            rm -rf OMCompiler/3rdParty/moo/third-party/{fmt,Ipopt.cmake}
            cp -r ${mooFmt} OMCompiler/3rdParty/moo/third-party/fmt
            cp -r ${mooIpopt} OMCompiler/3rdParty/moo/third-party/Ipopt.cmake
            chmod -R u+w OMCompiler/3rdParty/moo/third-party/Ipopt.cmake
            rm -rf OMCompiler/3rdParty/moo/third-party/Ipopt.cmake/Ipopt/sources
            cp -r ${ipopt} OMCompiler/3rdParty/moo/third-party/Ipopt.cmake/Ipopt/sources
            mkdir -p OMCompiler/3rdParty/moo/third-party/Ipopt.cmake/ThirdParty/MUMPS/sources
            tar -xf ${mumps} --strip-components=1 \
              -C OMCompiler/3rdParty/moo/third-party/Ipopt.cmake/ThirdParty/MUMPS/sources
            cp -r ${fmilibrary} OMCompiler/3rdParty/fmi-library
            cp -r ${bomc} OMCompiler/Compiler/boot/bomc
            cp -r ${crmlDiagram} OMEdit/OMEditLIB/Resources/crml-diagram
            chmod -R u+w OMCompiler/3rdParty OMCompiler/Compiler/boot/bomc \
              OMEdit/OMEditLIB/Resources/crml-diagram
            )
          '';

          # SUNDIALS' FindKLU returns early when the in-tree SuiteSparse target
          # exists but leaves KLU_FOUND false, which CMake treats as failure.
          postPatch = ''
            sed -i 's/^    set(KLU_SUITESPARSE_TARGET ON)$/    set(KLU_SUITESPARSE_TARGET ON)\n    set(KLU_FOUND TRUE)/' \
              OMCompiler/3rdParty/sundials/cmake/tpl/FindKLU.cmake
          '';

          preConfigure = ''
            export CARGO_HOME=$TMPDIR/cargo-home
            mkdir -p "$CARGO_HOME"
            cat > "$CARGO_HOME/config.toml" <<EOF
            [source.crates-io]
            replace-with = "vendored-sources"

            [source.vendored-sources]
            directory = "${cargoVendor}"

            [net]
            offline = true
            EOF
          '';

          nativeBuildInputs = nativeBuildInputs pkgs;
          buildInputs = buildInputs pkgs;

          cmakeFlags = [
            "-DCMAKE_BUILD_TYPE=Release"
            "-DOM_USE_CCACHE=OFF"
            "-DOM_ENABLE_TESTSUITE=OFF"
            "-DOM_ENABLE_OMSIMULATOR=OFF"
            "-DOM_ENABLE_OMSENS_QT=OFF"
            "-DOM_OMOPTIM_ENABLE=OFF"
            "-DOM_ENABLE_DOCS=OFF"
            "-DOM_UPDATE_TRANSLATIONS=OFF"
            "-DOM_OMEDIT_BUNDLE_LANGUAGE_SERVER=OFF"
          ];

          enableParallelBuilding = true;
          doCheck = false;

          # OMEdit, OMShell and OMNotebook link the compiler and build the
          # simulation in-process, so they need the toolchain in their own
          # environment, not only omc. Run after wrapQtAppsHook so the Qt
          # wrapper keeps its plugin paths.
          preFixup = ''
            wrapSimulationEnv() {
              for prog in omc OMEdit OMShell OMShell-terminal OMNotebook OMPlot; do
                if [ -x "$out/bin/$prog" ]; then
                  wrapProgram "$out/bin/$prog" \
                    --prefix PATH : ${simulationPath} \
                    --prefix LIBRARY_PATH : ${simulationLibPath} \
                    --prefix LD_LIBRARY_PATH : ${simulationLibPath} \
                    --prefix PKG_CONFIG_PATH : ${simulationPkgConfigPath} \
                    --prefix NIX_LDFLAGS " " "${simulationLdFlags}"
                fi
              done
            }
            postFixupHooks+=(wrapSimulationEnv)
          '';

          meta = {
            description = "Modelica compiler and simulation environment";
            homepage = "https://openmodelica.org";
            license = lib.licenses.gpl3Only;
            platforms = lib.platforms.linux;
            mainProgram = "omc";
          };
        };
    in
    {
      packages = forAllSystems (
        pkgs: _:
        let
          pkg = mkOpenModelica pkgs;
        in
        {
          default = pkg;
          openmodelica = pkg;
        }
      );

      apps = forAllSystems (
        pkgs: system:
        let
          pkg = self.packages.${system}.default;
        in
        {
          default = {
            type = "app";
            program = "${pkg}/bin/omc";
          };
          omc = {
            type = "app";
            program = "${pkg}/bin/omc";
          };
          omedit = {
            type = "app";
            program = "${pkg}/bin/OMEdit";
          };
        }
      );

      devShells = forAllSystems (
        pkgs: _: {
          default = pkgs.mkShell {
            name = "openmodelica";

            nativeBuildInputs = nativeBuildInputs pkgs ++ [ pkgs.ccache ];
            buildInputs = buildInputs pkgs;

            shellHook = ''
              if [ ! -e OMCompiler/3rdParty/CMakeLists.txt ]; then
                echo "warning: git submodules are not initialized."
                echo "         run: git submodule update --init --recursive"
              fi
              echo "Build with:"
              echo '  cmake -S . -B build_cmake -DCMAKE_BUILD_TYPE=Release \'
              echo '    -DOM_ENABLE_OMSIMULATOR=OFF -DOM_ENABLE_OMSENS_QT=OFF \'
              echo '    -DOM_OMEDIT_BUNDLE_LANGUAGE_SERVER=OFF'
              echo '  cmake --build build_cmake --target install --parallel $(nproc)'
              echo "  ./build_cmake/install_cmake/bin/omc --help"
            '';
          };
        }
      );

      formatter = forAllSystems (pkgs: _: pkgs.nixfmt);
    };
}
