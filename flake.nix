{
  description = "Typst presentations with mermaid diagram support";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      typstEnvFor = pkgs: pkgs.typst.withPackages (ps: [
        ps.touying
        ps.cetz
        ps.cetz-plot
        ps.fletcher
        ps.codly
        ps.codly-languages
      ]);

      presentations = [ "m131_obase" "m135_rust_fearless_concurrency" ];
    in
    {
      packages = forAllSystems (pkgs:
        let
          buildPresentation = name: pkgs.runCommand "presentation-${name}" {
            nativeBuildInputs = [ (typstEnvFor pkgs) ];
          } ''
            cd ${./presentations}/${name}
            mkdir -p $out
            typst compile -f pdf --font-path ${pkgs.noto-fonts-color-emoji}/share/fonts main.typ $out/${name}.pdf
          '';
          built = nixpkgs.lib.genAttrs presentations buildPresentation;

          m135_rust_fearless_concurrency_demo = pkgs.rustPlatform.buildRustPackage {
            pname = "fearless";
            version = "0.1.0";
            src = ./presentations/m135_rust_fearless_concurrency;
            cargoLock.lockFile = ./presentations/m135_rust_fearless_concurrency/Cargo.lock;
          };
        in
        built // {
          inherit m135_rust_fearless_concurrency_demo;
          default = pkgs.linkFarm "presentations"
            (map (n: { name = n; path = built.${n}; }) presentations);
        }
      );

      apps = forAllSystems (pkgs:
        let
          present = name: {
            type = "app";
            program = "${pkgs.writeShellScript "present-${name}" ''
              exec ${pkgs.pympress}/bin/pympress ${self.packages.${pkgs.system}.${name}}/${name}.pdf
            ''}";
          };
        in
        nixpkgs.lib.genAttrs presentations present
      );

      devShells = forAllSystems (pkgs:
        let
          typstEnv = typstEnvFor pkgs;
        in
        {
          default = pkgs.mkShell {
            packages = [
              typstEnv
              pkgs.tinymist
              pkgs.mermaid-cli
              pkgs.pympress
              # rust demo
              pkgs.cargo
              pkgs.rustc
              pkgs.rust-analyzer
              pkgs.clippy
            ];
            # tinymist resolves @preview packages from the nix store instead of downloading
            env.TYPST_PACKAGE_CACHE_PATH = "${typstEnv}/lib/typst/packages";
            shellHook = "exec ${pkgs.fish}/bin/fish";
          };
        });
    };
}
