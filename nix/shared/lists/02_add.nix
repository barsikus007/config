{ pkgs }:
#? add (historically, these packages were unavailable in ubuntu/scoop base repos or had different names)
#! +152Mb to default host
with pkgs;
[
  bun # * ubuntu:-
  eza
  croc # * ubuntu:-
  mosh
  tmux
  zellij # * ubuntu:-
  yazi # * ubuntu:-
  starship
  fastfetch
  systemctl-tui # * ubuntu:- # * termux:-
  lazygit # * ubuntu:-
  lazydocker # * ubuntu:- # * termux:-

  zsh
]
