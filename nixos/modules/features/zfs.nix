####### Configuration for the ZFS feature ######################################
##                                                                            ##
## * Enable autoscrub and autosnapshot                                        ##
## * Install sanoid                                                           ##
## * Option to let disko and disko-zfs manage the system zpool                ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (lib) mkDefault mkEnableOption mkIf mkOption;
  inherit (lib.types) bool;

  cfg = config.confkit.features.zfs;
in

{
  options.confkit.features.zfs = {
    enable = mkEnableOption "configuration for ZFS";

    disko.enable = mkOption {
      type = bool;
      default = false;
      example = true;
      description = ''
        Whether to let disko and disko-zfs manage the datasets of the system
        zpool. It requires `confkit.features.zfs.enable`.

        The host must declare its disks and the system zpool in
        `disko.devices`. confkit then declares in the zpool the datasets of
        `confkit.zfs.datasets`, and their undeclared ancestors with
        `canmount=off`.

        With `confkit.features.fileSystems.enable`, the host must also
        declare its ESP in `disko.devices`, mounted on `/boot`.

        disko creates the layout at install time only. This also enables
        disko-zfs (`disko.zfs.enable`), which syncs the live datasets with
        the configuration at every boot and switch, before the file systems
        are mounted:

        * it creates the missing datasets;
        * it sets the declared properties that differ;
        * it unsets the undeclared properties whose source is `local`;
        * it never destroys a dataset, but prints a `zfs destroy` line for
          each undeclared one.

        It runs on every zpool of the host. Ignore what it must not manage
        with `confkit.zfs.ignoredDatasets` and
        `confkit.zfs.ignoredProperties`, and other zpools with
        `disko.zfs.settings.ignoredDatasets`.

        Run `nixos-rebuild dry-activate` to print the plan before switching.
        A failed `zfs` command does not fail the service: read
        `journalctl -u disko-zfs`.

        Do not run `disko --mode format` on a live system.
      '';
    };
  };

  config = mkIf cfg.enable {

    ########################################################################
    ##                            Boot process                            ##
    ########################################################################

    # TODO: Remove when updating to NixOS 27.05.
    # NOTE: The default is false only from `system.stateVersion = "26.11"` on.
    boot.zfs.forceImportRoot = false;

    ########################################################################
    ##                              Services                              ##
    ########################################################################

    services = {
      zfs = {
        autoSnapshot.enable = mkDefault true;
        autoScrub.enable = mkDefault true;
      };
    };

    ########################################################################
    ##                          System packages                           ##
    ########################################################################

    environment.systemPackages = [ pkgs.sanoid ];

    ########################################################################
    ##                           Shell aliases                            ##
    ########################################################################

    environment.shellAliases = {
      disable-zfs-snapshots = mkDefault ''
        sudo systemctl stop zfs-snapshot-frequent.timer && \
        sudo systemctl stop zfs-snapshot-hourly.timer && \
        sudo systemctl stop zfs-snapshot-daily.timer && \
        sudo systemctl stop zfs-snapshot-weekly.timer && \
        sudo systemctl stop zfs-snapshot-monthly.timer
      '';

      enable-zfs-snapshots = mkDefault ''
        sudo systemctl start zfs-snapshot-frequent.timer && \
        sudo systemctl start zfs-snapshot-hourly.timer && \
        sudo systemctl start zfs-snapshot-daily.timer && \
        sudo systemctl start zfs-snapshot-weekly.timer && \
        sudo systemctl start zfs-snapshot-monthly.timer
      '';
    };
  };
}
