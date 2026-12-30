{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  outputs = { nixpkgs, ... }:
    let
      projectTitle = "Tilde — In-process consoles for Haskell";
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      perSystem = system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib;
          hs = pkgs.haskellPackages;
          core = with hs; [ base mtl transformers stm containers ];
          examples = with hs; [
            async bytestring directory filepath process time sqlite-simple
            gloss brick vty vty-crossplatform
            wai warp wai-extra wai-app-static scotty http-types unliftio-core
          ];
          tests = with hs; [ temporary http-client ];
          compiler = hs.ghcWithPackages (_: core ++ examples ++ tests ++ [ hs.inspection-testing ]);
          source = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./tilde.cabal ./README.md ./src ./app ./examples ./test ./upstream
            ];
          };
          guiTools = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
            pkgs.xorg-server pkgs.xdotool
          ];
          demoPython = pkgs.python3.withPackages (p: [ p.pyte p.pygments p.pillow ]
            ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ p.mss ]);
          previewTools = [ (pkgs.python3.withPackages (p: [ p.playwright ])) ]
            ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.chromium ];
          recordings = pkgs.runCommand "tilde-recordings" {
            nativeBuildInputs = [ demoPython pkgs.asciinema pkgs.ffmpeg-headless ];
          } ''
            export HOME="$TMPDIR"
            mkdir "$out"
            cp ${./demos/recordings}/*.{cast,webm} "$out/"
            python3 ${./demos}/render.py --dir "$out" --root ${source}
            for file in "$out"/*.cast; do
              asciinema convert -f raw "$file" - >/dev/null
            done
          '';
          playDemos = pkgs.writeShellApplication {
            name = "terminal-sessions";
            runtimeInputs = [ pkgs.asciinema ];
            text = ''
              printf '\033[?1049h'
              trap 'printf "\033[0m\033[?25h\033[?1049l"' EXIT
              asciinema play --quiet "$@" ${recordings}/tour.cast
            '';
          };
          package = hs.mkDerivation {
            pname = "tilde";
            description = projectTitle;
            version = "0.1.0.0";
            src = source;
            isLibrary = true;
            isExecutable = true;
            libraryHaskellDepends = core ++ examples;
            executableHaskellDepends = core ++ examples;
            testHaskellDepends = core ++ examples ++ tests;
            doCheck = true;
            doHaddock = false;
            buildTools = [ pkgs.makeWrapper ];
            postInstall = ''
              install -Dm644 -t "$out/share/doc/tilde" upstream/*.LICENSE
              wrapProgram "$out/bin/directory-watcher" --prefix PATH : ${lib.makeBinPath [ pkgs.bash ]}
            '';
            mainProgram = "tilde";
          };
          names = [
            "tilde" "log-monitor" "job-worker" "directory-watcher"
            "config-service" "gloss-game" "brick-game" "static-server" "scotty-console"
            "signal-console"
          ];
          app = name: {
            type = "app";
            meta.description = if name == "tilde" then projectTitle else "Tilde — ${name}";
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
          packages = { default = package; tilde = package; inherit recordings; };
          apps = lib.genAttrs names app // {
            default = app "tilde";
            demos = {
              type = "app";
              meta.description = "Replay Tilde’s terminal sessions";
              program = "${playDemos}/bin/terminal-sessions";
            };
          };
          checks = {
            inherit package recordings;
            readme = check "readme-excerpts" [ pkgs.python3 ] "python3 test/readme.py";
            regions = check "region-escapes" [ compiler ] "bash test/regions.sh";
            signals = check "signal-erasure" [ compiler ] ''
              ghc -v0 -O2 -XGHC2021 -XGADTs -XLambdaCase -isrc -iexamples \
                -outputdir build --make -no-link test/inspection/Signal.hs
            '';
            upstream = check "upstream-patches" [ pkgs.patch ]
              "bash upstream/verify.sh ${hs.wai-app-static.src} ${hs.scotty.src}";
          } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            player = check "offline-player" previewTools ''
              export HOME="$TMPDIR"
              export FONTCONFIG_FILE=${pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; }}
              python3 ${./demos}/check_player.py --dir ${recordings}
            '';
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
              compiler pkgs.cabal-install pkgs.python3 pkgs.patch pkgs.curl pkgs.sqlite pkgs.bash
            ] ++ guiTools;
          };
          devShells.demos = pkgs.mkShell ({
            packages = [ demoPython pkgs.asciinema pkgs.curl pkgs.ffmpeg-headless ] ++ guiTools;
            TERMINFO = "${pkgs.ncurses}/share/terminfo";
          } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.mesa ];
            LIBGL_DRIVERS_PATH = "${pkgs.mesa}/lib/dri";
            __GLX_VENDOR_LIBRARY_NAME = "mesa";
          });
          devShells.demo-preview = pkgs.mkShell { packages = previewTools; };
        };
      all = nixpkgs.lib.genAttrs systems perSystem;
    in nixpkgs.lib.genAttrs [ "packages" "apps" "checks" "devShells" ]
      (key: nixpkgs.lib.mapAttrs (_: outputs: outputs.${key}) all);
}
