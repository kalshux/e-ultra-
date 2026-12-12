# nix-env -if https://github.com/kalshux/e-ultra-/archive/main.tar.gz
{ pkgs ? import <nixpkgs> { } }:
pkgs.callPackage ./package.nix { }
