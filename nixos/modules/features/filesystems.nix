####### Configuration for the file systems #####################################
##                                                                            ##
## * Complete system file system layout for ZFS                               ##
## * Possibility to mount / on tmpfs, including file systems for applications ##
##   that need some persistence                                               ##
##                                                                            ##
################################################################################

{ config, options, lib, pkgs, ... }:

let
  inherit (lib) mapAttrs mkDefault mkEnableOption mkIf mkOption mkRemovedOptionModule;
  inherit (lib.types) bool nullOr str;
  inherit (pkgs.lib.confkit) defaultFsOptions;

  cfg = config.confkit.features.fileSystems;
  opt = options.confkit.features.fileSystems;
  disko = config.confkit.features.zfs.disko.enable;
in

{
  imports = [
    (mkRemovedOptionModule [ "confkit" "features" "fileSystems" "fs" ] ''
      confkit now only supports ZFS for the OS, so this option is not needed
      anymore. If you were using btrfs, you need to stay on a previous version
      of confkit or to define your file systems yourself.
    '')

    (mkRemovedOptionModule [ "confkit" "features" "fileSystems" "btrfs" "device" ] ''
      confkit does not support btrfs for the OS anymore.
    '')
  ];

  options = {
    confkit.features.fileSystems = {
      enable = mkEnableOption "configuration for file systems";

      rootOnTmpfs = mkOption {
        type = bool;
        default = false;
        example = true;
        description = "Whether to mount / on tmpfs.";
      };

      tmpOnTmpfs = mkOption {
        type = bool;
        default = false;
        example = true;
        description = ''
          Whether to mount /tmp on tmpfs. This has no effect if
          confkit.features.fileSystem.rootOnTmpfs is set to true.
        '';
      };

      bootPartition = mkOption {
        type = str;
        default = "/dev/disk/by-label/boot";
        example = "/dev/sda1";
        description = ''
          The boot partition. It must not be set when
          `confkit.features.zfs.disko.enable` is true: declare the ESP in
          `disko.devices` instead, mounted on `/boot`.
        '';
      };

      reservation = mkOption {
        type = nullOr str;
        default = null;
        example = "1G";
        description = ''
          Space to keep free in the system zpool.

          When set, confkit declares a `reserved` dataset that is never mounted,
          with this size as `refreservation`. When the zpool is full, free the
          space to recover with:

              zfs set refreservation=none <zpool>/reserved

          It requires `confkit.features.zfs.disko.enable`.
        '';
      };
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      (mkIf cfg.rootOnTmpfs {
        assertion = config.confkit.info.machineId != null;
        message = "You must set config.confkit.info.machineId when mounting / on tmpfs.";
      })

      (mkIf disko {
        assertion = opt.bootPartition.highestPrio >= 1500;
        message = ''
          confkit.features.fileSystems.bootPartition must not be set when
          confkit.features.zfs.disko.enable is true. Declare the ESP in
          disko.devices instead, mounted on /boot.
        '';
      })

      (mkIf (cfg.reservation != null) {
        assertion = disko;
        message = ''
          confkit.features.fileSystems.reservation requires
          confkit.features.zfs.disko.enable.
        '';
      })

      (mkIf disko {
        assertion = config.fileSystems ? "/boot";
        message = ''
          confkit.features.zfs.disko.enable is true, but nothing is mounted on
          /boot. Declare the ESP in disko.devices, mounted on /boot.
        '';
      })
    ];

    ######################################################################
    ##                          File systems                            ##
    ######################################################################

    fileSystems = {
      "/" = mkIf cfg.rootOnTmpfs {
        device = "tmpfs";
        fsType = "tmpfs";
        options = [ "mode=755" ];
      };

      "/boot" = mkIf (!disko) {
        device = cfg.bootPartition;
        fsType = "auto";
        # Keep the random seed of systemd-boot readable by root only.
        options = defaultFsOptions ++ [ "fmask=0077" "dmask=0077" ];
      };
    };

    confkit.zfs = {
      # Setup conservative mount options for the root filesystem.
      rootProperties = mapAttrs (_: mkDefault) {
        mountpoint = "none";
        canmount = "off";
        atime = "off";
        devices = "off";
        exec = "off";
        setuid = "off";
      };

      datasets = {
        ##############
        ## Skeleton ##
        ##############

        "local".properties.mountpoint = "legacy";
        "system".properties.mountpoint = "legacy";

        ####################
        ## Reserved space ##
        ####################

        "reserved" = mkIf (cfg.reservation != null) {
          properties = {
            mountpoint = "none";
            refreservation = cfg.reservation;
            "com.sun:auto-snapshot" = mkDefault "false";
            "syncoid:sync" = mkDefault "false";
          };
        };

        #############################
        ## Always present datasets ##
        #############################

        "local/nix" = {
          mountpoint = "/nix";
          neededForBoot = true;
          properties = { exec = "on"; setuid = "on"; };
        };

        "system/root".mountpoint = mkDefault "/root";

        ##################################
        ## Datasets for persistent root ##
        ##################################

        "system/ROOT" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/";
          neededForBoot = true;
          properties = { exec = "on"; setuid = "on"; };
        };

        "local/tmp" = mkIf (!cfg.rootOnTmpfs && !cfg.tmpOnTmpfs) {
          mountpoint = "/tmp";
          neededForBoot = true;
          properties = mapAttrs (_: mkDefault) {
            # systemd-tmpfiles uses the access time to clean up old files.
            atime = "on";
            exec = "on";
            setuid = "on";
          };
        };

        "system/var" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var";
          neededForBoot = true;
        };

        "system/var/cache" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/cache";
          neededForBoot = true;
          properties.atime = mkDefault "on";
        };

        "system/var/db" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/db";
          neededForBoot = true;
          properties.atime = mkDefault "on";
        };

        "system/var/lib" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/lib";
          neededForBoot = true;
          properties.atime = mkDefault "on";
        };

        "system/var/log" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/log";
          neededForBoot = true;
          properties.atime = mkDefault "on";
        };

        "system/var/spool" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/spool";
          neededForBoot = true;
          properties.atime = mkDefault "on";
        };

        "local/var/tmp" = mkIf (!cfg.rootOnTmpfs) {
          mountpoint = "/var/tmp";
          neededForBoot = true;
          # systemd-tmpfiles uses the access time to clean up old files.
          properties.atime = mkDefault "on";
        };

        #############################################
        ## Persistence datasets when / is on tmpfs ##
        #############################################

        "system/data/utmp" = mkIf cfg.rootOnTmpfs {
          mountpoint = "/persist/utmp";
        };

        "system/data/systemd" = mkIf cfg.rootOnTmpfs {
          mountpoint = "/var/lib/systemd";
          neededForBoot = true;
        };

        "system/data/journal" = mkIf cfg.rootOnTmpfs {
          mountpoint = "/var/log/journal";
          neededForBoot = true;
        };
      };
    };

    ######################################################################
    ##                           Persistence                            ##
    ######################################################################

    # As / is mounted on tmpfs, some links have to be created to the persistent
    # filesystems on each boot.

    environment.etc = mkIf cfg.rootOnTmpfs {
      # Provide custom rules to link utmp files to /persist.
      "tmpfiles.d/var.conf".source = lib.mkForce ../../res/tmpfiles-var.conf;
    };

    ######################################################################
    ##                       Other configuration                        ##
    ######################################################################

    # Avoid sudo lectures after each reboot.
    security.sudo.extraConfig = mkIf cfg.rootOnTmpfs ''
      Defaults lecture = never
    '';
  };
}
