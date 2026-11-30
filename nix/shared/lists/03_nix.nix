{ pkgs }:
let
  treefmt-with-config = import ../../treefmt.nix { inherit pkgs; };
in
with pkgs;
[
  dix
  rom
  nurl
  nix-tree
  deploy-rs
  hydra-check
  nixos-anywhere

  nixd
  tree-sitter
  tree-sitter-grammars.tree-sitter-nix

  treefmt-with-config
  treefmt-with-config.nix-lint
]
