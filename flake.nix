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
      ]);

      presentations = [ "m131_obase" ];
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
        in
        built // {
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
            ];
            # tinymist resolves @preview packages from the nix store instead of downloading
            env.TYPST_PACKAGE_CACHE_PATH = "${typstEnv}/lib/typst/packages";
            shellHook = "exec ${pkgs.fish}/bin/fish";
          };
        });
    };
}
