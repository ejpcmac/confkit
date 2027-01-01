####### Configuration for Zsh ##################################################
##                                                                            ##
## * Configure the prompt to be blue in Nix shells                            ##
## * Provide the elixir and nix-shell plugins for Oh My Zsh                   ##
## * Optionally enable Oh My Zsh with nix-shell and sudo plugins              ##
## * Use the Bazik Oh My Zsh theme from confkit                               ##
## * Provide the confkit.prgorams.zsh.plugins configuration option to select  ##
##   which plugins from confkit/zsh are to be installed $HOME/.zsh            ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (builtins) readFile listToAttrs;
  inherit (lib) mkDefault mkEnableOption mkIf mkMerge mkOption;
  inherit (lib.types) bool listOf str;
  cfg = config.confkit.programs.zsh;

  # Themes and plugins that are not bundled with Oh My Zsh.
  ohMyZshCustom = pkgs.linkFarm "oh-my-zsh-custom" {
    "themes/bazik.zsh-theme" = ../../../zsh/themes/bazik.zsh-theme;

    "plugins/nix-shell" = "${pkgs.zsh-nix-shell}/share/zsh-nix-shell";

    "plugins/elixir" = pkgs.fetchFromGitHub {
      owner = "gusaiani";
      repo = "elixir-oh-my-zsh";
      rev = "291c6856c88278aed7b3e352b83359b55450be57";
      hash = "sha256-vyFeudW+1f1ExRbhKrQFpil9s/C0QWQEGGsf7bRaxm8=";
    };
  };
in

{
  options.confkit.programs.zsh = {
    enable = mkEnableOption "the confkit home configuration for Zsh";

    plugins = mkOption {
      type = listOf str;
      default = [ "aliases" "nix" ];
      example = [ "aliases" "git" "nix" ];
      description = ''
        The list of plugins to enable.

        A plugin is a file in confkit/zsh. For instance, to include aliases
        defined in confkit/zsh/nix.zsh, set confkit.zsh.plugins = [ "nix" ];
      '';
    };

    ohMyZsh = mkOption {
      type = bool;
      default = false;
      example = true;
      description = "Whether to enable Oh My Zsh.";
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      programs.zsh = {
        enable = true;
        initContent = readFile ../../../zsh/config/home_init.zsh;

        oh-my-zsh = mkIf cfg.ohMyZsh {
          enable = true;
          custom = mkDefault "${ohMyZshCustom}";
          theme = mkDefault "bazik";
          plugins = [ "nix-shell" "sudo" ];
        };
      };
    }

    {
      home.file = listToAttrs (map
        (plugin: {
          name = ".zsh/${plugin}.zsh";
          value.source = ../../../zsh + "/${plugin}.zsh";
        })
        cfg.plugins);
    }
  ]);
}
