####### ZFS datasets of the system zpool #######################################
##                                                                            ##
## * Declaration of ZFS datasets through `datasets`                           ##
## * Optional management of the datasets by disko                             ##
## * Sync of the live datasets with disko-zfs when disko is enabled           ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (lib)
    any attrNames attrValues concatMap filter filterAttrs genAttrs hasSuffix
    length literalExpression mapAttrs mapAttrs' mkIf mkMerge mkOption
    mkRenamedOptionModule nameValuePair splitString sublist subtractLists
    unique;
  inherit (lib.types) attrsOf bool listOf nullOr str submodule;
  inherit (pkgs.lib.confkit) defaultFsOptions;

  cfg = config.confkit.zfs;
  disko = config.confkit.features.zfs.disko.enable;

  datasetType = submodule ({ config, ... }: {
    options = {
      mountpoint = mkOption {
        type = nullOr str;
        default = null;
        example = "/persist/foo";
        description = ''
          Where to mount the dataset. When `null`, the dataset is not mounted
          and gets `canmount=off` when disko is enabled.
        '';
      };

      mountOptions = mkOption {
        type = listOf str;
        default = defaultMountOptions config.properties;
        defaultText = literalExpression ''
          [ "noatime" "nodev" "noexec" "nosuid" ] minus the options negated by `properties`
        '';
        example = [ "noatime" "nodev" "nosuid" ];
        description = ''
          The mount options.

          By default, `noatime,nodev,noexec,nosuid` without the ones that
          `properties` turns on: `atime = "on"` drops `noatime`,
          `devices = "on"` drops `nodev`, `exec = "on"` drops `noexec` and
          `setuid = "on"` drops `nosuid`. Set a property, not the mount options,
          to enable one of them.
        '';
      };

      neededForBoot = mkOption {
        type = bool;
        default = false;
        example = true;
        description = "Whether the file system must be mounted in the initrd.";
      };

      properties = mkOption {
        type = attrsOf str;
        default = { };
        example = { recordsize = "32K"; };
        description = ''
          ZFS properties of the dataset.

          When disko is enabled, disko sets them at install time, and
          disko-zfs enforces them at every boot and switch. Any property that is
          not present in this set is automatically unset by disko-zfs if its
          source is `local`.

          Without disko, they only drive the default `mountOptions`, and must
          be set on the dataset by hand.
        '';
      };
    };
  });

  ## The default mount options of a dataset: `defaultFsOptions`, without the
  ## ones negated by a property set to `on`.
  defaultMountOptions = properties:
    let
      enabled = filter (property: properties.${property} or null == "on")
        (attrNames negatedOptions);
      mountOptions = subtractLists (map (property: negatedOptions.${property}) enabled)
        defaultFsOptions;
    in
    if mountOptions == [ ] then [ "defaults" ] else mountOptions;

  ## The mount options of `defaultFsOptions` negated by each ZFS property.
  negatedOptions = {
    atime = "noatime";
    devices = "nodev";
    exec = "noexec";
    setuid = "nosuid";
  };

  ## The list of zpools defined by disko.
  diskoPools = concatMap (disk: poolsOf disk.content)
    (attrValues config.disko.devices.disk);

  poolsOf = content:
    if content == null then [ ]
    else if content.type == "zfs" then [ content.pool ]
    else if content.type == "gpt" then
      concatMap (partition: poolsOf partition.content)
        (attrValues content.partitions)
    else if content ? content then poolsOf content.content
    else [ ];

  ## The datasets that have a mountpoint.
  datasetsWithMountpoint = filterAttrs (_: dataset: dataset.mountpoint != null)
    cfg.datasets;

  ## The undeclared parents of declared datasets.
  ##
  ## This creates parents with `canmount=off` without needing to declare them by
  ## hand.
  derivedParents =
    let declared = attrNames cfg.datasets; in
    filter (path: !(builtins.elem path declared))
      (unique (concatMap ancestorsOf declared));

  ## Lists the ancestors of a dataset path, without the pool root:
  ## `a/b/c` gives `[ "a" "a/b" ]`.
  ancestorsOf = path:
    let components = splitString "/" path; in
    map (n: builtins.concatStringsSep "/" (sublist 0 n components))
      (builtins.genList (n: n + 1) (length components - 1));

  ## Turns an ignored path into disko-zfs globs: `a/b` gives the dataset and
  ## its descendants, `a/b/*` its descendants only.
  ignoredGlobs = path:
    if hasSuffix "/*" path then [ "${cfg.zpool}/${path}" ]
    else [ "${cfg.zpool}/${path}" "${cfg.zpool}/${path}/*" ];

  ## Mounts a dataset without disko.
  mkFsMount = path: dataset:
    nameValuePair dataset.mountpoint {
      device = "${cfg.zpool}/${path}";
      fsType = "zfs";
      options = dataset.mountOptions;
      inherit (dataset) neededForBoot;
    };

  ## Declares a dataset for disko.
  ##
  ## A mounted dataset gets `mountpoint=legacy`, so that it is mounted through
  ## `fileSystems`. The other ones get `canmount=off`.
  mkDiskoDataset = dataset:
    if dataset.mountpoint != null then {
      type = "zfs_fs";
      inherit (dataset) mountpoint mountOptions;
      options = { mountpoint = "legacy"; } // dataset.properties;
    } else parentDataset dataset.properties;

  ## Declares a parent dataset that is never mounted.
  parentDataset = options: {
    type = "zfs_fs";
    options = { canmount = "off"; } // options;
  };
in

{
  imports = [
    (mkRenamedOptionModule
      [ "confkit" "features" "fileSystems" "zfs" "zpool" ]
      [ "confkit" "zfs" "zpool" ])
  ];

  options = {
    confkit.zfs = {
      zpool = mkOption {
        type = str;
        default = config.networking.hostName;
        example = "zroot";
        description = "The system zpool name.";
      };

      rootProperties = mkOption {
        type = attrsOf str;
        default = { };
        example = { "com.sun:auto-snapshot" = "true"; };
        description = ''
          ZFS properties of the root dataset of the system zpool, set by disko
          at install time and enforced by disko-zfs at every boot and switch.
          They are ignored when `confkit.features.zfs.disko.enable` is false.
        '';
      };

      datasets = mkOption {
        type = attrsOf datasetType;
        default = { };
        example = literalExpression ''
          {
            "system/data/foo" = { mountpoint = "/persist/foo"; };
            "system/data/cache" = {
              mountpoint = "/persist/cache";
              properties."com.sun:auto-snapshot" = "false";
            };
          }
        '';
        description = ''
          ZFS datasets of the system zpool, by path relative to the zpool.

          With `confkit.features.zfs.disko.enable` set to true, each dataset is
          also declared in `disko.devices`, so that disko creates it at install
          time and disko-zfs on the live system. Datasets are set with
          `mountpoint=legacy` when they have a `mountpoint`, `canmount=off`
          otherwise.

          Without disko, each dataset with a `mountpoint` is a plain
          `fileSystems` mount, and must be created by hand. The other ones
          are ignored.
        '';
      };

      ignoredDatasets = mkOption {
        type = listOf str;
        default = [ ];
        example = [ "user" "system/data/docker/state/*" ];
        description = ''
          Datasets of the system zpool that disko-zfs must not manage, by path
          relative to the zpool. `<path>` ignores the dataset and its
          descendants, `<path>/*` its descendants only. disko-zfs neither
          creates them, changes their properties nor reports them.

          Use it for datasets managed by hand or by another program. Other
          zpools are not covered: ignore them with
          `disko.zfs.settings.ignoredDatasets`, as `<pool>` and `<pool>/*`.

          Only used when `confkit.features.zfs.disko.enable` is true.
        '';
      };

      ignoredProperties = mkOption {
        type = listOf str;
        default = [ ];
        example = [ "net.example:last-backup" ];
        description = ''
          ZFS properties that disko-zfs must not manage, on every dataset:
          it neither sets nor unsets them. Use it for properties set at
          runtime, for instance by scripts. confkit already ignores
          `nixos:shutdown-time`.

          Only used when `confkit.features.zfs.disko.enable` is true.
        '';
      };
    };
  };

  config = mkMerge [
    ########################################################################
    ##                      Datasets without disko                        ##
    ########################################################################

    (mkIf (!disko) {
      fileSystems = mapAttrs' mkFsMount datasetsWithMountpoint;
    })

    ########################################################################
    ##                        Datasets with disko                         ##
    ########################################################################

    (mkIf disko {
      assertions = [
        {
          assertion = any (pool: pool == cfg.zpool) diskoPools;
          message = ''
            confkit.features.zfs.disko.enable is true, but no disk in
            disko.devices contains the zpool ${cfg.zpool}. Declare it in
            disko.devices, or set confkit.zfs.zpool.
          '';
        }
      ];

      disko.zfs = {
        enable = true;

        settings = {
          ignoredDatasets = concatMap ignoredGlobs cfg.ignoredDatasets;

          ignoredProperties = [
            # Runtime value set by NixOS at shutdown.
            "nixos:shutdown-time"
          ] ++ cfg.ignoredProperties;
        };
      };

      disko.devices.zpool.${cfg.zpool} = {
        rootFsOptions = cfg.rootProperties;

        datasets =
          genAttrs derivedParents (_: parentDataset { })
          // mapAttrs (_: mkDiskoDataset) cfg.datasets;
      };

      fileSystems = mapAttrs'
        (_: dataset:
          nameValuePair dataset.mountpoint {
            # Set neededForBoot for dataset requiring it, as disko does not
            # handle this setting.
            inherit (dataset) neededForBoot;

            # TODO: Remove when it is fixed upstream in disko-zfs.
            # See: https://github.com/numtide/disko-zfs/issues/9
            options = [ "x-systemd.wants=disko-zfs.service" ];
          })
        datasetsWithMountpoint;
    })
  ];
}
