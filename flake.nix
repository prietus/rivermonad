{
  description = "An xmonad-style tiling window manager for the river Wayland compositor";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      eachSystem = f:
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ]
          (system: f nixpkgs.legacyPackages.${system} self.packages.${system}.rivermonad);
    in
    {
      packages = eachSystem (pkgs: rivermonad: {
        rivermonad = pkgs.callPackage ./packaging/nix/package.nix { };
        default = rivermonad;
      });

      devShells = eachSystem (pkgs: rivermonad: {
        default = rivermonad.haskellPackages.shellFor {
          packages = p: [ p.rivermonad ];
          nativeBuildInputs = [ pkgs.cabal-install ];
        };
      });

      checks = eachSystem (pkgs: rivermonad: {
        configuration = pkgs.runCommand "rivermonad-configuration"
          { nativeBuildInputs = [ rivermonad ]; } ''
          export HOME=$PWD
          install -D ${./examples/rivermonad.hs} .config/rivermonad/rivermonad.hs
          rivermonad --recompile
          .cache/rivermonad/rivermonad-*-linux --version | tee $out
        '';
      });
    };
}
