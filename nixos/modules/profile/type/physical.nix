####### Configuration profile for physical machines ############################
##                                                                            ##
## * Enable Chrony and smartd                                                 ##
## * Update the CPU microcode when the intel feature is enabled               ##
## * Install lm_sensors                                                       ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (lib) mkDefault mkIf;

  fs = config.confkit.features.fileSystems;
in

{
  config = mkIf (builtins.elem "physical" config.confkit.profile.type) {

    ########################################################################
    ##                            File systems                            ##
    ########################################################################

    confkit.zfs.datasets = mkIf (fs.enable && fs.rootOnTmpfs) {
      "system/data/chrony".mountpoint = mkDefault "/var/lib/chrony";
      "system/data/fwupd".mountpoint = mkDefault "/var/lib/fwupd";
    };

    ########################################################################
    ##                              Services                              ##
    ########################################################################

    services = {
      chrony.enable = mkDefault true;
      fwupd.enable = mkDefault true;
      smartd.enable = mkDefault true;
    };

    ########################################################################
    ##                          System packages                           ##
    ########################################################################

    environment.systemPackages = with pkgs; [
      # Utilities
      lm_sensors
    ];
  };
}
