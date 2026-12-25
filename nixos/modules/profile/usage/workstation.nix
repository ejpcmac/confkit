####### Configuration profile for workstations #################################
##                                                                            ##
## * Install ntfs3g                                                           ##
## * Enable PulseAudio and ALSA sound                                         ##
## * Use NetworkManager to manage network interfaces                          ##
## * Enable CUPS, pcscd and xserver                                           ##
## * Enable FUSE, so that users can mount FUSE file systems like sshfs        ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (lib) mkDefault mkIf;

  hostName = config.networking.hostName;
  layout = config.confkit.keyboard.layout;
  fs = config.confkit.features.fileSystems;
in

{
  config = mkIf (builtins.elem "workstation" config.confkit.profile.usage) {

    ########################################################################
    ##                            File systems                            ##
    ########################################################################

    confkit.zfs.datasets = mkIf fs.enable {
      "local/config" = {
        mountpoint = mkDefault "/config";
        properties.exec = mkDefault "on";
      };

      "system/data/cups" = mkIf fs.rootOnTmpfs {
        mountpoint = mkDefault "/persist/cups";
      };

      "system/data/NetworkManager/connections" = mkIf fs.rootOnTmpfs {
        mountpoint = mkDefault "/persist/NetworkManager/connections";
      };

      "system/data/AccountsService" = mkIf fs.rootOnTmpfs {
        mountpoint = mkDefault "/var/lib/AccountsService";
      };

      "system/data/NetworkManager/state" = mkIf fs.rootOnTmpfs {
        mountpoint = mkDefault "/var/lib/NetworkManager";
      };
    };

    ########################################################################
    ##                            Persistence                             ##
    ########################################################################

    environment.etc = mkIf fs.rootOnTmpfs {
      # Link the NixOS configuration to the config repository.
      "nixos/flake.nix".source = "/config/Nix/${hostName}/flake.nix";
      "nixos/hardware-configuration.nix".source = "/config/Nix/${hostName}/hardware-configuration.nix";

      # Persisted non-static files in /etc
      "NetworkManager/system-connections".source = "/persist/NetworkManager/connections";
    };

    systemd.tmpfiles.rules = mkIf fs.rootOnTmpfs [
      "z /persist/cups 755 root root - -"
      "L+ /var/lib/cups - - - - /persist/cups"

      "z /persist/NetworkManager/connections 700 root root - -"
    ];

    ########################################################################
    ##                             Networking                             ##
    ########################################################################

    networking = {
      networkmanager.enable = mkDefault true;
    };

    ########################################################################
    ##                              Services                              ##
    ########################################################################

    services = {
      pcscd.enable = mkDefault true;
      printing.enable = mkDefault true;
      udisks2.enable = mkDefault true;

      libinput = {
        # Enable touchpad support with natural scrolling.
        touchpad.naturalScrolling = mkDefault true;
      };

      xserver = {
        enable = mkDefault true;

        xkb = {
          # Configure the keyboard layout if it has been set in
          # confkit.keyboard.layout.
          layout = mkIf (layout == "bépo") "fr";
          variant = mkIf (layout == "bépo") "bepo_afnor";
        };
      };
    };

    ########################################################################
    ##                              Programs                              ##
    ########################################################################

    programs.fuse.enable = mkDefault true;

    ########################################################################
    ##                          System packages                           ##
    ########################################################################

    environment.systemPackages = with pkgs; [
      # Utilities
      ntfs3g
    ];
  };
}
