{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs = { nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      perSystem = system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib;
          hs = pkgs.haskellPackages;
          core = with hs; [ base mtl transformers stm containers ];
          examples = with hs; [
            async bytestring directory filepath time sqlite-simple
            gloss brick vty vty-crossplatform
            wai warp wai-extra wai-app-static scotty http-types unliftio-core
          ];
          tests = with hs; [ temporary http-client ];
          compiler = hs.ghcWithPackages (_: core ++ examples ++ tests);
          source = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./repl-theory.cabal ./src ./app ./examples ./test ./upstream
            ];
          };
          guiTools = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pkgs.xorg-server pkgs.xdotool
          ];
          package = hs.mkDerivation {
            pname = "repl-theory";
            version = "0.1.0.0";
            src = source;
            isLibrary = true;
            isExecutable = true;
            libraryHaskellDepends = core ++ examples;
            executableHaskellDepends = core ++ examples;
            testHaskellDepends = core ++ examples ++ tests;
            doCheck = true;
            doHaddock = false;
            postInstall = ''
              install -Dm644 -t "$out/share/doc/repl-theory" upstream/*.LICENSE
            '';
            mainProgram = "repl-theory";
          };
          names = [
            "repl-theory" "log-monitor" "job-worker" "directory-watcher"
            "config-service" "gloss-game" "brick-game" "static-server" "scotty-console"
          ];
          app = name: {
            type = "app";
            meta.description = "REPL as a type — ${name}";
            program = "${package}/bin/${name}";
          };
          check = name: tools: script: pkgs.runCommand name {
            nativeBuildInputs = tools;
          } ''
            cp -r ${source} project
            chmod -R u+w project
            cd project
            ${script}
            touch $out
          '';
        in {
          packages = { default = package; repl-theory = package; };
          apps = lib.genAttrs names app // { default = app "repl-theory"; };
          checks = {
            inherit package;
            regions = check "region-escapes" [ compiler ] "bash test/regions.sh";
            upstream = check "upstream-patches" [ pkgs.patch ]
              "bash upstream/verify.sh ${hs.wai-app-static.src} ${hs.scotty.src}";
          } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            smoke = check "interactive-smoke" ([ pkgs.python3 ] ++ guiTools) ''
              export TERMINFO=${pkgs.ncurses}/share/terminfo
              export LD_LIBRARY_PATH=${pkgs.mesa}/lib
              export __GLX_VENDOR_LIBRARY_NAME=mesa
              export LIBGL_DRIVERS_PATH=${pkgs.mesa}/lib/dri
              export __EGL_VENDOR_LIBRARY_DIRS=${pkgs.mesa}/share/glvnd/egl_vendor.d
              python3 -u test/smoke.py ${package}/bin
            '';
          };
          devShells.default = pkgs.mkShell {
            packages = [
              compiler pkgs.cabal-install pkgs.python3 pkgs.patch pkgs.curl pkgs.sqlite
            ] ++ guiTools;
          };
        };
      all = nixpkgs.lib.genAttrs systems perSystem;
    in nixpkgs.lib.genAttrs [ "packages" "apps" "checks" "devShells" ]
      (key: nixpkgs.lib.mapAttrs (_: outputs: outputs.${key}) all);
}
