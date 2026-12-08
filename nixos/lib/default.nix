let
  defaultFsOptions = [ "noatime" "nodev" "noexec" "nosuid" ];
in

{
  ## Generates a ZFS file system mount.
  mkFs = config:
    { volumePath
    , options ? defaultFsOptions
    , neededForBoot ? false
    }:

    let
      cfg = config.confkit.features.fileSystems;
    in

    {
      device = "${cfg.zfs.zpool}${volumePath}";
      fsType = "zfs";
      inherit options neededForBoot;
    };

  ## Default file system options.
  inherit defaultFsOptions;
}
