# rivermonad, with a ghc that sees its library to compile
# ~/.config/rivermonad/rivermonad.hs at run time.
#
# More Haskell packages for the configuration:
#   rivermonad.override { extraPackages = hp: [ hp.aeson ]; }
{ lib
, runCommand
, makeWrapper
, writeShellScript
, coreutils
, haskellPackages
, extraPackages ? (_: [ ])
}:

let
  # Without what the package does not use, so that a change there does not
  # build it again.
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.difference ../.. (lib.fileset.unions (map lib.fileset.maybeMissing [
      ../../.github
      ../../docs
      ../../examples/dotfiles
      ../../flake.lock
      ../../flake.nix
      ../../packaging
      ../../wiki
    ]));
  };

  hp = haskellPackages.extend (final: _: {
    rivermonad = final.callCabal2nix "rivermonad" src { };
  });

  ghc = hp.ghcWithPackages (p: [ p.rivermonad ] ++ extraPackages p);

  # The `ghc` rivermonad finds in PATH. A session keeps the PATH it was
  # started with, so after an update mod-q still runs the old one: it hands
  # over to the ghc of the rivermonad that is installed now.
  ghcScript = writeShellScript "ghc" ''
    ghc=${ghc}/bin/ghc
    if now=$(command -v rivermonad); then
      now=$(${coreutils}/bin/readlink -f "$now")
      now=''${now%/bin/rivermonad}/libexec/rivermonad/ghc
      if [ -x "$now" ]; then ghc=$now; fi
    fi
    exec "$ghc" "$@"
  '';

  # rivermonad compiles the configuration again when the build is older than
  # the program. That is not enough here: a store path can be older than the
  # last build and still be new to the user (nixos-rebuild boot, a
  # rollback). So note which ghc the build is for, and make it look old when
  # that changes; if the configuration does not compile, it is still there.
  checkBuild = writeShellScript "rivermonad-check-build" ''
    if [ $# -eq 0 ]; then
      cache=''${XDG_CACHE_HOME:-$HOME/.cache}/rivermonad
      if [ "$(${coreutils}/bin/cat "$cache/nix-ghc" 2>/dev/null)" != ${ghc} ]; then
        for build in "$cache"/rivermonad-*-linux; do
          ${coreutils}/bin/touch -c -d @0 "$build" || true
        done
        ${coreutils}/bin/mkdir -p "$cache" && echo ${ghc} > "$cache/nix-ghc" || true
      fi
    fi
  '';
in
runCommand "rivermonad-${hp.rivermonad.version}"
{
  nativeBuildInputs = [ makeWrapper ];
  passthru = {
    inherit ghc;
    haskellPackages = hp;
  };
  meta = {
    description = "xmonad-style tiling window manager for the river Wayland compositor";
    homepage = "https://github.com/prietus/rivermonad";
    license = lib.licenses.bsd3;
    platforms = lib.platforms.linux;
    mainProgram = "rivermonad";
  };
} ''
  # Only ghc goes in PATH: the bin of ghcWithPackages has a rivermonad too,
  # the one without this wrapper.
  mkdir -p $out/libexec/rivermonad/bin
  ln -s ${ghc}/bin/ghc $out/libexec/rivermonad/ghc
  ln -s ${ghcScript} $out/libexec/rivermonad/bin/ghc

  makeWrapper ${hp.rivermonad}/bin/rivermonad $out/bin/rivermonad \
    --run '. ${checkBuild}' \
    --prefix PATH : $out/libexec/rivermonad/bin
''
