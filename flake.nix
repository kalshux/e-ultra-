{
  description = "e ultra: type English, get Linux";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll (pkgs: rec {
        e-ultra = pkgs.callPackage ./package.nix { };
        default = e-ultra;
      });
      overlays.default = final: prev: { e-ultra = final.callPackage ./package.nix { }; };
    };
}
