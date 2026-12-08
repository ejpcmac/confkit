let
  defaultFsOptions = [ "noatime" "nodev" "noexec" "nosuid" ];
in

{
  ## Generates a ZFS file system mount.
  ##
  ## DEPRECATED: Use `confkit.zfs.datasets` instead. When
  ## `confkit.features.zfs.disko.enable` is true, a file system mounted with
  ## `mkFs` is still mounted, but disko does not create its dataset.
  mkFs = config:
    { volumePath
    , options ? defaultFsOptions
    , neededForBoot ? false
    }:

    let
      cfg = config.confkit.zfs;
    in

    builtins.trace
      ("warning: confkit: `mkFs` is deprecated (volume ${volumePath}), "
        + "use `confkit.zfs.datasets` instead.")
      {
        device = "${cfg.zpool}${volumePath}";
        fsType = "zfs";
        inherit options neededForBoot;
      };

  ## Default file system options.
  inherit defaultFsOptions;
}
