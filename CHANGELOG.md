# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [develop-26.11] - Rolling release

*Development channel for NixOS 26.11 (status: ongoing development)*

### Changed

* **BREAKING** [home-manager/Polybar] Compute the used memory like `htop`,
    counting neither the cache nor the reclaimable part of the ZFS ARC. This is
    breaking because `module/memory` is now a `custom/script`: if you override
    its `label`, use `%output%` instead of the `internal/memory` tokens like
    `%mb_used%`.
* **BREAKING** [home-manager/Zsh] Install the `elixir` and `nix-shell` plugins
    for Oh My Zsh with Nix, along with the Bazik theme. This is breaking because
    `programs.zsh.oh-my-zsh.custom` now defaults to a directory in the Nix store
    instead of `~/.zsh-custom`: if you have other plugins or themes there, set
    this option to your own directory and provide `nix-shell` and Bazik in it.

### Removed

* **BREAKING** [Zsh/aliases] Remove `zi`, `zu`, `install-zsh-plugins` and
    `update-zsh-plugins`, now that the plugins are installed with Nix.

## [stable-26.11] - Rolling release

*Maintenance channel for NixOS 26.11 (status: ongoing maintenance)*

### Added

* [NixOS/Utilities] Install `dix`.

## [release-26.11] - 2026-12-25

*Initial release for NixOS 26.11*

### Highlights

This version reworks how `confkit` handles the file systems of the OS. ZFS
datasets are now declared through the new `confkit.zfs` module, which can
optionally let [disko](https://github.com/nix-community/disko) create them at
install time and [disko-zfs](https://github.com/numtide/disko-zfs) keep them in
sync with the configuration on the live system. btrfs is not supported anymore.

It also requires Jujutsu 0.47.1+ and renames a few Jujutsu aliases. See the
migration guide at the end of these highlights.

#### Declarative ZFS datasets

The datasets of the system zpool are now declared in `confkit.zfs.datasets`, by
path relative to the zpool. `confkit.features.fileSystems` declares its whole
layout through it, so you can override any of its datasets, and you can add
your own:

```nix
{
  confkit.zfs.datasets = {
    "system/data/foo".mountpoint = "/persist/foo";

    # Cache dataset with disabled auto-snapshot.
    "system/data/cache" = {
      mountpoint = "/persist/cache";
      properties."com.sun:auto-snapshot" = "false";
    };

    # Dataset for scripts with `exec=on`.
    "local/scripts" = {
      mountpoint = "/scripts";
      properties.exec = "on";
    };
  };
}
```

The default mount options are `noatime,nodev,noexec,nosuid`, minus the ones
turned on by the `atime`, `devices`, `exec` and `setuid` properties: set the
property, not the mount option.

#### Optional management by disko and disko-zfs

When you set `confkit.features.zfs.disko.enable = true`, each dataset of
`confkit.zfs.datasets` is also declared in `disko.devices`. disko creates the
whole layout when installing the host, and disko-zfs syncs the live datasets
with the configuration at every boot and switch:

* it creates the missing datasets;
* it sets the declared properties that differ;
* it unsets the undeclared properties whose source is `local`;
* it never destroys a dataset, but prints a `zfs destroy` line for each
    undeclared one.

The host must declare its disks, the system zpool and, with
`confkit.features.fileSystems`, its ESP mounted on `/boot`:

```nix
{
  confkit.features.zfs = {
    enable = true;
    disko.enable = true;
  };

  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-XXXX";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              # Keep the random seed of systemd-boot readable by root only.
              mountOptions = [ "fmask=0077" "dmask=0077" ];
            };
          };

          zfs = {
            size = "100%";
            content = {
              type = "zfs";
              # Must match `confkit.zfs.zpool`, which defaults to the hostname.
              pool = "nixos-host";
            };
          };
        };
      };
    };

    zpool.nixos-host = {
      type = "zpool";
      options.ashift = "12";
    };
  };
}
```

With disko enabled, you can also:

* set the properties of the root dataset with `confkit.zfs.rootProperties`;
* keep free space in the zpool with `confkit.features.fileSystems.reservation`,
    to recover when it is full;
* exclude datasets and properties from disko-zfs with
    `confkit.zfs.ignoredDatasets` and `confkit.zfs.ignoredProperties`.

#### Migration guide

##### btrfs

If your OS runs on btrfs, define your file systems yourself and disable
`confkit.features.fileSystems`. In any case, remove
`confkit.features.fileSystems.fs` and
`confkit.features.fileSystems.btrfs.device` from your configuration: setting
them now fails the evaluation.

##### Zpool name

Rename `confkit.features.fileSystems.zfs.zpool` to `confkit.zfs.zpool`. The old
name still works, with a warning.

##### `mkFs`

`mkFs` is deprecated and prints a warning at each use. Replace each call with a
dataset in `confkit.zfs.datasets`: the attribute name is the `volumePath`
without its leading slash, and the `options` become properties.

If you were writing:

```nix
{
  fileSystems."/persist/foo" = mkFs {
    volumePath = "/system/data/foo";
    options = [ "noatime" "nodev" "nosuid" ];
  };
}
```

write this instead:

```nix
{
  confkit.zfs.datasets."system/data/foo" = {
    mountpoint = "/persist/foo";
    properties.exec = "on";
  };
}
```

Without disko, `properties` only drive the default mount options: set them on
the live datasets by hand if you want them there too.

##### Mount options

The layout of `confkit.features.fileSystems` now derives its mount options from
the properties of its datasets. Some of them change:

* `/` and `/nix`: `defaults` → `noatime,nodev`;
* `/tmp`: `defaults` → `nodev`;
* `/root`: `noatime,nodev,nosuid` → `noatime,nodev,noexec,nosuid`;
* `/persist/utmp` and `/var/log/journal` gain `noatime`.

If you run programs from `/root`, override it:

```nix
{
  confkit.zfs.datasets."system/root".properties.exec = "on";
}
```

##### Enabling disko on an existing host

Enabling disko is optional. On an existing host, disko never formats anything,
but disko-zfs changes the live zpool at the next switch. Before switching:

1. Declare your disks, the system zpool and the ESP in `disko.devices`, matching
    the current layout, as in the example above.
2. Remove `confkit.features.fileSystems.bootPartition`: it must not be set
    with disko. As `confkit` does not mount `/boot` anymore, add
    `fmask=0077` and `dmask=0077` to the `mountOptions` of the ESP.
3. Declare in `confkit.zfs.rootProperties` and `confkit.zfs.datasets` the
    local properties you rely on, like `compression` on the root dataset:
    disko-zfs unsets any local property that is not declared.
4. Declare or ignore with `confkit.zfs.ignoredDatasets` the datasets that
    `confkit` does not know about, like `user/home`, which ZFS mounts by
    itself.
5. Run `nixos-rebuild dry-activate` and read the plan printed by disko-zfs.
6. After switching, check `journalctl -u disko-zfs`: a failed `zfs` command
    does not fail the service.

**Never run `disko --mode format` on a live system.**

#### Jujutsu

`confkit.programs.jujutsu.package` must now be Jujutsu 0.47.1+. Some aliases
have been renamed or remapped:

| Before        | After         | Command                             |
| ------------- | ------------- | ----------------------------------- |
| `jrbd`        | `jrbo`        | `jj rebase -o`                      |
| `jbup`/`tbup` | `jbap`/`tbap` | `jj bookmark advance --to @-`       |
| `jpn`/`tpn`   | `jpb`/`tpb`   | `jj git push --bookmark`            |
| `jwr`/`twr`   | `jwf`/`twf`   | `jj workspace forget`               |
| —             | `jwr`/`twr`   | `jj workspace remove`               |

### Added

* [NixOS] Add support for NixOS 26.11.
* [NixOS/Profile/Laptop] Enable UPower, which tools like `throttled` 0.13+
    need to know the power source.
* [NixOS/Profile/Server] Generate an ML-DSA 44 / Ed25519 hybrid SSH host key
    in `/persist/ssh` when the root is on a tmpfs, like NixOS 26.11 does by
    default in `/etc/ssh`.
* [NixOS/Profile/Workstation] Enable FUSE, opt-in since NixOS 26.11, so that
    users can mount FUSE file systems like sshfs.
* [NixOS/Features/ZFS] Add `confkit.features.zfs.disko.enable` (default:
    `false`), to let disko create the datasets of `confkit.zfs.datasets` and
    disko-zfs to create the missing ones and sync properties during system
    activation.
* [NixOS/Features/FileSystems] Add `confkit.features.fileSystems.reservation`
    (default: `null`), to keep free space in the system zpool through a
    `reserved` dataset that is never mounted. It requires
    `confkit.features.zfs.disko.enable`.
* [NixOS/ZFS] Add `confkit.zfs.datasets` to declare ZFS datasets of the system
    zpool by path, with their `mountpoint`, `mountOptions`, `neededForBoot` and
    ZFS `properties` (set by disko-zfs). It replaces `mkFs`, and works with or
    without `confkit.features.fileSystems`, which declares its layout through
    it. The default `mountOptions` are `noatime,nodev,noexec,nosuid` minus the
    ones turned on by the `atime`, `devices`, `exec` and `setuid` properties.
* [NixOS/ZFS] Add `confkit.zfs.rootProperties`, the ZFS properties of the root
    dataset of the system zpool, set by disko.
    `confkit.features.fileSystems` sets `mountpoint=none`, `canmount=off`,
    `atime=off`, `devices=off`, `exec=off` and `setuid=off`.
* [NixOS/ZFS] Add `confkit.zfs.ignoredDatasets` to configure which dataset
    should not be managed by disko-zfs. Datasets are paths relative to the
    zpool: `<path>` ignores the dataset and its descendants, `<path>/*` its
    descendants only.
* [NixOS/ZFS] Add `confkit.zfs.ignoredProperties` to configure which properties
    should not be synchronised by disko-zfs. By default, `nixos:shutdown-time`
    is ignored.
* [home-manager/Jujutsu] Add support for Jujutsu 0.47.1+.
* [Zsh/Jujutsu] Add `jarr` / `tarr` for `jj arrange`.
* [Zsh/Jujutsu] Add `jco` / `tco` for `jj converge`.
* [Zsh/Jujutsu] Add `jba` / `tba` for `jj bookmark advance`.
* [Zsh/Jujutsu] Add `jtt` / `ttt` for `jj tag track` and `jtu` / `ttu` for
    `jj tag untrack`.
* [Zsh/Jujutsu] Add `jwf` / `twf` for `jj workspace forget`.
* [Zsh/Jujutsu] Add `jptag` / `tptag` for `jj git push --tag`.
* [Zsh/Jujutsu] Add `jce` / `tce` for `jj config edit`.
* [Zsh/Jujutsu] Add `jors` / `tors` for `jj operation restore`.

### Changed

* **BREAKING** [Zsh/Jujutsu] Rename `jrbd` to `jrbo`, to match `trbo` and
    `jj rebase -o`.
* **BREAKING** [Zsh/Jujutsu] Rename `jbup` / `tbup` to `jbap` / `tbap`, now
    using `jj bookmark advance --to @-`.
* **BREAKING** [Zsh/Jujutsu] Remap `jwr` / `twr`  to `jj workspace remove`
    instead of `jj workspace forget`.
* **BREAKING** [Zsh/Jujutsu] Rename `jpn` / `tpn` to `jpb` / `tpb`, as they no
    longer pass `--allow-new`, removed in Jujutsu 0.47.1.
* [NixOS/ZFS] Rename `confkit.features.fileSystems.zfs.zpool` to
    `confkit.zfs.zpool`.
* [home-manager/Jujutsu] Use the one-line template in `jj arrange`.
* [home-manager/Jujutsu] Use the pager in the default `jj` command.
* [Zsh/Jujutsu] Use the pager in `js` / `ts`, `jbl` / `tbl` and `jbla` / `tbla`.

### Deprecated

* [NixOS/Lib] Deprecate `mkFs` in favour of `confkit.zfs.datasets`.

### Fixed

* [Zsh/Jujutsu] Fix `jbla` / `tbla` for Jujutsu 0.47.1, which removed
    `jj bookmark list --all`.
* [Zsh/Jujutsu] Fix `jup` calling `tp` instead of `jp`.
* [Zsh/ZFS] Do not fail in `zfs-create-current` / `zcc` when the created file
    system is not mounted, like with `-o canmount=off`.

### Removed

* **BREAKING** [NixOS/Features/FileSystems] Remove support for btrfs, with the
    `confkit.features.fileSystems.fs` and
    `confkit.features.fileSystems.btrfs.device` options. ZFS is now the only
    supported file system for the OS.
* [home-manager/Jujutsu] Remove support for Jujutsu versions prior to 0.47.1.

## [stable-26.05] - 2026-10-04—2026-12-25

*Maintenance channel for NixOS 26.05 (status: closed)*

### Fixed

* [NixOS/Profile/Physical] Mount `/system/data/fwupd` directly on
    `/var/lib/fwupd` instead of linking it from `/persist/fwupd`, as systemd
    refuses a symlink as the `StateDirectory` of `fwupd-refresh.service`.

### Security

* [NixOS/Filesystems] Mount `/boot` with `fmask=0077` and `dmask=0077`, so
    that the random seed of systemd-boot is not world-readable.

## [release-26.05] - 2026-10-04

*Initial release for NixOS 26.05*

### Added

* [NixOS] Add support for NixOS 26.05.

### Changed

* **BREAKING** [NixOS/Utilities] Replace unmaintained `neofetch` by `hyfetch`,
    providing the `neowofetch` fork.

## [stable-25.11] - 2026-01-11—2026-10-04

*Maintenance channel for NixOS 25.11 (status: closed)*

### Added

* [home-manager/Jujutsu] Add support for Jujutsu 0.37+.

## [release-25.11] - 2026-01-11

*Initial release for NixOS 25.11*

### Added

* [NixOS] Add support for NixOS 25.11.
* [Zsh/direnv] Add support for macOS in `nixify`.
* [Zsh/direnv] Add a `nixify-rust` function to initialise a Rust devshell.

### Changed

* **BREAKING** [Zsh/direnv] Use VSCodium to edit the `flake.nix` in `nixify`.
* **BREAKING** [Zsh/Rust] Put `$HOME/.cargo/bin` before system paths in `$PATH`.

### Removed

* [NixOS] Remove support for NixOS 25.05.

## [stable-25.05] - 2025-05-29—2026-01-11

*Maintenance channel for NixOS 25.05 (status: closed)*

### Added

* [home-manager/Jujutsu] Add a configuration for Jujutsu, enabled via
    `confkit.programs.jujutsu.enable`. As Jujutsu evolves fast, it requires that
    `confkit.programs.jujutus.package` is set to the latest version of Jujutsu.
    In the same way as the Git module, this module configures user information
    and signature from `confkit.identity`.
* [Zsh/Themes/bazik] Add support for Jujutsu in the VSC prompt, printing current
    change, closest bookmark with distance information and status, and remote
    status.
* [Zsh/Jujutsu] Add `jujutsu` and `jujutsu-bépo` plugins defining aliases for
    Jujutsu. The `jujutsu-bépo` replaces the initial `j` in all aliases with a
    `t`, which is much more ergonomic when using the BÉPO keyboard layout.

### Changed

* [Zsh/Themes/bazik] Make the VCS prompt asynchronous.
* [Zsh/Themes/bazik] Print the Git remote status right of the branch (was left).

## [release-25.05] - 2025-05-29

*Initial release for NixOS 25.05*

### Added

* [NixOS] Add support for NixOS 25.05.
* [NixOS/Nix] Add a `confkit.programs.nix.nh.enable` option to enable `nh` for
    OS operations, including replacing the standard `nix-gc` service by `nh
    clean all`.
* [NixOS/Utilities] Add `nvd`.
* [home-manager/dua] Add a `confkit.programs.dua.enable` option to use `dua`
    instead of the original `du`.
* [home-manager/eza] Add a `confkit.programs.eza.enable` option to use
    `eza` instead of `ls`, defining several aliases:
    * `ls` for `eza --icons`,
    * `la` for `eza --icons -a`,
    * `ll` for `eza --icons -lbghMS --group-directories-first`,
    * `lla` for `ll -aa`,
    * `llt` for `ll -TL2`,
    * `llta` for `llt -a`,
    * `lltt` for `ll -T`,
    * `lltta` for `lltt -a`.
* [Zsh/Git] Add `gdne` for `git diff --no-ext-diff` to allow creating a
    patch-compatible diff when `diff.external` is set.
* [Zsh/Git] Add `glgps` for `git log --stat --patch --ext-diff
    --show-signature`.
* [Zsh/Nix] Add aliases for `nh`:
    * `nos` for `nh os switch --ask -- --keep-going`,
    * `nob` for `nh os boot --ask -- --keep-going`,
    * `not` for `nh os test --ask -- --keep-going`,
    * `nhs` for `nh home switch --ask -- --keep-going`,
    * `nca` for `nh clean all --ask --nogcroots --keep-since 1M`,
    * `ncaa` for `nh clean all --ask --keep-since 1M`,
    * `ncaaa` for `nh clean all --ask`.
* [Zsh/ZFS] Add the following new semantic listing aliases:
    * `[w]zlb[c]` for listing properties related to backup,
    * `[w]zlm[c]` for listing properties related to the mount status,
    * `[w]zlp[c]` for listing general properties.

### Changed

* **BREAKING** [home-manager/Git] Set `diff.external` to use `diffstastic`. This
    is breaking because `git diff` now print a human-readable, yet not
    patch-compatible output. Use `git diff --no-ext-diff` to generate a
    patch-compatible diff instead.
* **BREAKING** [home-manager/Git] Enable `rerere`. This should not be a big
    deal, but this changes the behaviour of Git when dealing with conflicts.
* **BREAKING** [ranger] Map `dU` to `dua interactive`.
* **BREAKING** [Zsh/Nix] Remap `ns` to `nh search` instead of `nix search`.
* **BREAKING** [Zsh/ZFS] Rename `zlb` to `zlbm` for listing bookmarks to let
    space for the new `zlb` alias that list backup information.
* [NixOS/Nix] Garbage-collect at the end of each month ([#1]).
* [home-manager/root] Use `eza` instead of `ls`.
* [home-manager/root] Use `dua` instead of `du`.
* [ranger] Map `du` to `dua --apparent-size`.
* [Zsh/Git] Update aliases to use the external diff tool:
    * `gsh` is now `git show --ext-diff`,
    * `glgp` is now `git log --stat --patch --ext-diff`.
* [Zsh/Git] Do not delete `.jj/` in `gclean`.
* [Zsh/Nix] Add `--print-build-logs` and `--keep-going` to `snors` and `snorb`.
* [Zsh/ZFS] Move `available` before `used` in `[w]zl[c]`.
* [Zsh/ZFS] Add `quota`, `compressratio` and `compression` to `[w]zlsp[c]`.

### Removed

* [NixOS] Remove support for NixOS 24.11.
* [Zsh/Git] Remove aliases for the legacy `hub` GitHub CLI.
* [Zsh/ZFS] Remove the `[w]zl2[c]`, `[w]zl3[c]`, and `[w]zlas[c]` aliases in
    favour of the new `[w]zlb[c]`, `[w]zlm[c]` and `[w]zlp[c]`.

### Fixed

* **BREAKING** [NixOS/Features/Filesystems] Create filesystems for persistence
    only when `confkit.features.fileSystems.rootOnTmpfs` is `true`. This notably
    removes mounpoints for the following file systems if it is set to `false`:
    * `/persist/systemd`,
    * `/persist/utmp`,
    * `/var/log/journal`.
* [home-manager/root] Switch `home.stateVersion` to `24.11`.

[#1]: https://github.com/ejpcmac/confkit/issues/1

## [stable-24.11] - 2024-12-22—2025-05-29

*Maintenance channel for NixOS 24.11 (status: closed)*

### Added

* [NixOS/Utilities] Add `difftastic` and `dua`.
* [Zsh/ZFS] Add aliases for handling filesystems under the current working
    directory by their relative name:
    * `pwz` prints the ZFS filesystem whose mointpoint matches `$(pwd)`, if any
        (even if it is not mounted);
    * `zlc`, `zl2c`, `zl3c`, `zlspc`, `zlasc` and `zlsc` work like `zl`, `zl2`,
        `zl3`, `zlsp`, `zlas` and `zls`, but start from `$(pwz)`;
    * `zgac` for `zfs get all $(pwz)`;
    * `zcc` creates a new filesystem under `$(pwz)` and changes its owner to the
        current user;
    * `zccnm` (no-mount) for `zcc -o canmount=off`;
    * `zccnb` (no-backup) for `zcc -o com.sun:auto-snapshot=off -o
        syncoid:sync=false`;
    * `zdc` recursively destroys a filesystem under `$(pwz)`, showing upfront
        what would be destroyed and asking for a confirmation;
    * `zmvc` renames a filesystem under `$(pwz)`,
    * `ctz` converts a directory to a ZFS filesystem,
    * `uctz` unconverts a directory from a ZFS filesystem.

### Fixed

* [home-manager/Programs/GPG] Switch the key server to `hkps://keys.openpgp.org`
    and do not automatically retrieve keys.
* [Zsh/direnv] Remove `rust-toolchain.toml` from the watch list of the `.envrc`
    generated by `nixify`, which was there needlessly.

## [release-24.11] - 2024-12-22

*Initial release for NixOS 24.11*

### Added

* [NixOS] Add support for NixOS 24.11.
* [Zsh/Rust] Add aliases for managing crates in the `Cargo.toml`:
    * `cad` for `cargo add --dev`,
    * `cab` for `cargo add --build`,
    * `crm` for `cargo remove`,
    * `cu` for `cargo update`.

### Changed

* **BREAKING** [NixOS/Profile/Workstation] Use PipeWire instead of PulseAudio.
* **BREAKING** [Zsh/direnv] Update `nixify` to use Nix Flakes.
* **BREAKING** [Zsh/Rust] Define `ca` for `cargo add` instead of `cargo audit`.

### Removed

* [NixOS] Remove support for NixOS 24.05.
* [Zsh/Rust] Remove the `cia` alias that installed some arbitrary cargo plugins.
    It is preferred to install them in the `flake.nix` of each project.

## [stable-24.05] - 2024-08-03—2024-12-22

*Maintenance channel for NixOS 24.05 (status: closed)*

### Added

* [Flake] Expose the newly created lib at `lib`.
* [Lib] Introduce a library, featuring a `channel` attribute to get the current
    channel.
* [Zsh/Git] Add a `grbim [branch]` function for `git rebase -i $(git merge-base
    HEAD $branch)`. The default value for `branch` is `develop`.
* [Zsh/Git] Add aliases for `git-z`:
    * `gzi` for `git z init`,
    * `gzu` for `git z update`,
    * `gzc` for `git z commit`.
* [Zsh/Nix] Add `nisp` for `nix-shell -p`.
* [Zsh/Rust] Add aliases for `cargo nextest`:
    * `cnt` for `cargo nextest run`,
    * `cntw` for `cargo watch -x "nextest run"`.
* [Zsh/Rust] Add `cxc` for `cargo xtask check`.

### Changed

* [Zsh/Nix] Add `--print-build-logs` to the `nb` and `nd` aliases.

### Fixed

* [home-manager/Services/Polybar] Unswap the icons for memory and CPU.
* [Tmux] Set the `default-terminal` to `tmux-256color`.

## [release-24.05] - 2024-08-03

*Initial release for NixOS 24.05*

### Added

* [NixOS] Add support for NixOS 24.05.
* [NixOS/Utilities] Add `trippy`.

### Changed

* [NixOS/Utilities] Replace `screenfetch` by `neofetch`.
* [home-manager/Services/Polybar] Define a new `module/tray` of type
    `internal/tray` and use it in `bar/main` instead of the legacy tray
    mechanism. You can use this new module if you have custom bars.
* [home-manager/Services/Polybar] Refresh network data every second.
* [home-manager/Services/Polybar] Refresh battery data every two seconds.
* [home-manager/Services/Polybar] Set the charging battery animation rate to
    500ms.

### Removed

* [NixOS] Remove support for NixOS 23.11.

## [0.0.20] - 2024-01-01

### Added

* [NixOS] Add support for NixOS 23.11.
* [home-manager/Services/Polybar] Add a `confkit.services.polybar` module to
    configure Polybar with several built-in modules.

### Changed

* [NixOS/Fonts] Enable subpixel aliasing. This was the default in NixOS 23.05,
    but NixOS 23.11 now aligns with fontconfig’s and GNOME’s default behaviour,
    which is to use greyscale aliasing, which is less appealing.

### Removed

* [NixOS] Remove support for NixOS 23.05.

## [0.0.19] - 2023-06-10

### Added

* [NixOS] Add support for NixOS 23.05.

## [0.0.18] - 2023-05-01

### Highlights

`confkit` is now designed to fit in a flake-powered configuration. For that
purpose:

* the NixOS and `home-manager` modules are available as the
    `nixosModules.confkit-nixos` and `nixosModules.confkit-home` flake
    attributes respectively,
* the `workstation` profile links `/etc/nixos/flake.nix` instead of
    `/etc/nixos/configuration.nix`,
* aliases for the `nix` command line have been updated.

To use `confkit` in your configuration, you do not need anymore to add `confkit`
as a Git submodule. Instead, you can use a `flake.nix` like this:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-22.11";
    # Add this input.
    confkit.url = "github:ejpcmac/confkit/v0.0.18";

    home-manager = {
      url = "github:nix-community/home-manager/release-22.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, ... }@inputs: {
    nixosConfigurations.nixos-host = inputs.nixpkgs.lib.nixosSystem rec {
      system = "x86_64-linux";
      # Add this to make `inputs` available inside the NixOS configuration.
      specialArgs = { inherit inputs system; };

      modules = [
        ./configuration.nix

        {
        # Add this to make `inputs` available inside the home configuration.
          home-manager.extraSpecialArgs = { inherit inputs system; };
        }
      ];
    };
  };
}
```

In your `configuration.nix`, you can then import the `confkit` NixOS module as
follows:

```nix
# Add `inputs` here.
{ inputs, pkgs, ... }:

{
  imports = [
    # Import the confkit NixOS module.
    inputs.confkit.nixosModules.confkit-nixos
  ];

  # ...
}
```

Similarly, in your `home.nix`, you can import the `confkit` module for
`home-manager`:

```nix
# Add `inputs` here.
{ inputs, pkgs, ... }:

{
  imports = [
    # Import the confkit home-manager module.
    inputs.confkit.nixosModules.confkit-home
  ];

  # ...
}
```

### Added

* [Flake] Expose the NixOS module as `nixosModules.confkit-nixos`.
* [Flake] Expose the home-manager module as `nixosModules.confkit-home`.
* [Flake] Expose the default root configuration as
    `nixosModules.home-config-root`.
* [Flake] Provide a flake template.
* [Zsh/Nix] Add aliases for the “new” `nix` command line.
* [Zsh/Nix] Add `diff-system` and `diff-home` to show the diff for system / home
    using `nix profile diff-closures`.

### Changed

* **BREAKING** [NixOS/Profile/Workstation] Link `/etc/nixos/flake.nix` instead
    of `/etc/nixos/configuration.nix.`.
* **BREAKING** [Zsh/Nix] `nb` is now `nix build` instead of `nix-build`.
* [Zsh/Nix] `nso` is now `nix store optimise` instead of `nix-store --optimise
    -v`.

### Removed

* [Zsh/Nix] Remove `nis`, `nisp` and `niss` aliases for `nix-shell`.
* [Zsh/Nix] Remove `bnorb`, `bnors`, `sbnorb` and `sbnorb`, which are not needed
    anymore to show the progression while building a NixOS system with flakes.
* [Zsh/Nix] Remove `esp`, `csp` and `dsp` which can be achieved by using `nix
    profile diff-closures`.
* [Zsh/Nix] Remove `ngcd` for `nix-garbage-collect -d` since it is a destructive
    operation, and too similar to `ngco` (older than 30 days) and `ngc` (no
    deletions).

## [0.0.17] - 2023-04-23

### Added

* [NixOs/Features/Utilities] Add `dmidecode`.
* [NixOS/Features/ZFS] Add `[enable|disable]-zfs-snapshots` aliases for enabling
    / disabling the ZFS auto-snapshot timers.
* [Zsh/ZFS] Add `zl3` / `wzl3` as a `zfs list` alias with a different property
    set than `zl` / `zl2`. Mainly suited for big screens.
* [Zsh/ZFS] Add specialised `zfs list` aliases:
    * `zlsp` / `wzlsp`: “ZFS List SPace” for `zfs list -o space`,
    * `zlas` / `wzlas`: “ZFS List Auto-Snapshot” for listing sizes and
        auto-snapshot info.
    * `zlb` / `wzlb`: “ZFS List Bookmarks” to list the bookmarks for the given
        dataset.
* [Zsh/ZFS] Add `[s]zpp[d]` for `[sudo] zpool checkpoint [-d]`

### Changed

* **BREAKING** [NixOS/Profile/Physical] Require a `/system/data/fwupd`
    filesystem when `confkit.features.fileSystems.enable` and
    `confkit.features.fileSystems.rootOnTmpfs` are set to `true`.
* [NixOS/Profile/Physical] Enable `services.fwupd`.
* [NixOS/Profile/Workstation] Mount `/config` with `exec=on`.
* [home-manager/Git] Set `push.autoSetupRemote = true`.
* [Nix] Format the files with `nixpkgs-fmt`.
* [ranger] Make compression / decompression shortcuts (`fa` / `fx` / `fz` /
    `fdz`) able to work on multiple archives.
* [Zsh/ZFS] Update `zl2` / `wzl2`: change `used` by `usedbydataset`, and remove
    `quota` and `devices`.

### Fixed

* [NixOS/Profile/Workstation] Enable `services.udisks2`, which is now disabled
    by default in NixOS 22.11.
* [home-manager/Git] Set `pull.rebase = "merges"` instead of the deprecated
    `pull.rebase = "preserve"`.
* [home-manager/GPG] Set the `disable-ccid` option for `scdaemon`, so that it
    properly works with `pcscd`.
* Add missing `mkDefault`.

## [0.0.16] - 2022-12-27

### Changed

* [home-manager/root] Switch `home.stateVersion` to `22.11`.

### Removed

* [NixOS] Remove support for NixOS 22.05.

### Fixed

* [NixOS/Programs/Nix] Make the settings actually work on NixOS 22.11.
* [NixOS/Programs/Nix] Fix warnings in NixOS 22.11.

## [0.0.15] - 2022-12-24

### Added

* [NixOS] Add support for NixOS 22.11.
* [NixOS/Features/Utilities] Add `fd`, `fzf` and `ripgrep`.
* [home-manager/Git] Configure for autosquash in rebase and add a `git fixup`
    alias.
* [Zsh/Git] Add aliases for `git worktree`.
* [Zsh/Git] Add an alias for `git fixup`.
* [ranger] Add commands to move and search using `fd` and `fzf`:
    * `x` lists directories under `~`, and cd to the selected one;
    * `X` does the same, including hidden and ignored files;
    * `gs` lists directories under the current directory, and cd to the selected
        one;
    * `*` lists files under the current directory, and selects the selected one.
* [ranger] Add `w` to open the current directory in `pcmanfm`.

### Changed

* [home-manager/root] Switch `home.stateVersion` to `22.05` to support NixOS
  22.11.

### Removed

* [Zsh/Nix] Remove `nix-env` aliases since using `nix-env` is a bad practice.

### Fixed

* [ranger] Do not leak memory when previewing ods / odp files.

## [0.0.14] - 2022-07-17

### Added

* [NixOS] Add support for NixOS 22.05.
* [Nix/Utilities] Re-add `vulnix` since it works properly on NixOS 21.05+.

### Changed

* [NixOS/Profile/Laptop] Install udev rules for `brightnessctl`.
* [NixOS/Profile/Workstation] Switch the bépo layout from `fr bepo` to `fr
    bepo_afnor`.
* [Zsh/Rust] Make `ctw` use `cargo-watch` instead of `cargo-testify`.

### Removed

* [NixOS] Drop support for NixOS 20.09, 21.05 and 21.11.

## [0.0.13] - 2021-06-13

### Added

* [NixOS/Features/Shell] Add `norb` as an alias to `nixos-rebuild boot`.
* [Zsh/Nix] Add `bnorb`, `snorb` and `sbnorb` as equivalent to `bnors`, `snors`
    and `sbnors`, but for `nixos-rebuild boot` instead of `nixos-rebuild switch`.

### Changed

* [home-manager/Git] Set the default branch name to `main`.
* [Zsh/ZFS] Show `canmount` property in `zl2` and `wzl2`.
* [Zsh/ZFS] Set the compression to `zstd` in `[s]zpcc`.

### Removed

* [NixOS] Drop support for NixOS 20.03.

### Fixed

* [NixOS] Add support for NixOS 21.05.
* [NixOS/Features/FileSystems] Fix the persistence for Chrony when `rootOnTmpfs`
    is set to `true`. The service from NixOS 20.09 wanted to set some properties
    to `/var/lib/chrony`, which was a symlink before this fix. As it does not
    work anymore with a symlink to `/persist/chrony`, we now mount directly the
    persistence file system to `/var/lib/chrony`.

## [0.0.12] - 2020-11-11

### Highlights

In addition to supporting NixOS 20.09, this new release brings a lot of new
features in the NixOS configuration module, as highlighted in the following
subsections. See the full changelog after the highlights for other minor
changes.

#### Configuration profiles

`confkit` now comes with out-of-the-box configuration profiles. You just have to
describe your machine type and usage to opt-in for the corresponding
configuration:

```nix
{
  confkit = {
    profile = {
      # Type can be "physical", "virtual", "container", "laptop".
      type = [ "physical" "laptop" ];

      # Usage can be "server" or "workstation".
      usage = [ "workstation" ];
    };
  };
}
```

See the configurations in `nixos/modules/profile/` for full details. You’ll note
that the `workstation` usage does not come with a pre-configured desktop
environment. This is on purpose. Configuration for such environment may come as
new *features* in future releases.

You can extend these profiles in your own configuration framework by creating a
conditional configuration module:

```nix
{ config, lib, pkgs, ... }:

{
  # Install Firefox on all your workstations.
  config = lib.mkIf (builtins.elem "workstation" config.confkit.profile.usage) {
    environment.systemPackages = [ pkgs.firefox ];
  };
}
```

If you have other machine types or usages, you can also register new types and
usages:

```nix
{
  confkit.extensions = {
    additionalTypes = [ "mainframe" "satellite" ];
    additionalUsages = [ "home" ];
  };
}
```

You can then define conditional configuration modules like for built-in types
and usages.

#### Machine info

In addition to configuration profiles, you can also now put relevant information
about your machine directly in your `confkit` configuration:

```nix
{
  confkit = {
    info = {
      name = "nixos-host";
      machineId = "c6dc57dbf4e9384215c6d0e6616d2ff2";
      location = "kerguelen";
    };
  };
}
```

If `name` is set, `confkit` configures `networking.hostName` for you. If
`machineId` is set, `confkit` sets the content of `/etc/machine-id` to it
declaratively, and also derives `networking.hostId` from its 8 first characters.
The `location` is currently not used in `confkit` itself, but you can use this
information in your own configuration framework to perform location-dependant
configuration, for instance:

```nix
{ config, lib, pkgs, ... }:

{
  config = lib.mkIf (config.confkit.info.location == "kerguelen") {
    location = {
      latitude = -49.35;
      longitude = 70.22;
    };

    time.timeZone = "Indian/Kerguelen";
  };
}
```

#### File systems configuration

In addition to the configuration profiles, `confkit` now ships with a
configuration for file systems intended for ZFS and btrfs users, inspired by
Graham Christensen’s [ZFS Datasets for
NixOS](https://grahamc.com/blog/nixos-on-zfs) article. It is an opt-in feature,
yet fully integrated with the profiles system, and comes in two flavours :
*persistent root* and *root on tmpfs*.

The persistent version uses the following layout:

```
root
├── local
│   ├── config (/config) (only on workstations)
│   ├── nix (/nix)
│   ├── tmp (/tmp)
│   └── var
│       ├── cache (/var/cache)
│       └── tmp (/var/tmp)
├── system
│   ├── ROOT (/)
│   ├── var (/var)
│   │   ├── db (/var/db)
│   │   ├── lib (/var/lib)
│   │   ├── log (/var/log)
│   │   └── spool (/var/spool)
│   └── root (/root)
└── user
    └── home (/home)
```

The `/config` mountpoint only exists in the `workstation` profile, because you
might prefer to use NixOps to push the configuration on other hosts. `/home` is
only configured for btrfs as for ZFS you might want to `zfs set
mountpoint=/home` so that all its child datasets are manager directly by the ZFS
subsystem.

When opting for / on tmpfs, confkit uses the following layout:

```
root
├── local
│   ├── config (/config) (only on workstations)
│   └── nix (/nix)
├── system
│   ├── data
│   │   ├── systemd (/persist/systemd)
│   │   ├── journal (/var/log/journal) (no symlink possible)
│   │   ├── utmp (/persist/utmp)
│   │   ├── chrony (/persist/chrony) (only on physical machines)
│   │   ├── sshd (/persist/sshd) (only on servers)
│   │   ...
│   └── root (/root)
└── user
    └── home (/home)
```

In this case, each service that needs persistence has its own dataset or
subvolume in `root/system/data/<service>`. It is generally mounted at
`/persist/<service>`, and the service configured to use this place. If the
service cannot be configured, a symlink to this directory / files is created
using `tmpfiles`. Finally, if the symlink is not an option, the dataset or
subvolume is mounted at the mandatory location.

This layout is fully integrated with the new `confkit` profile system: each
profile that configures services that needs persistence also configures the
relevant datasets. Please note that missing datasets are not created at the
moment, so you may need to create them yourself.

You can enable this new feature as follows:

```nix
{ config, lib, pkgs, ... }:

{
  confkit = {
    features = {
      fileSystems = {
        enable = true;  # Enable the configuration for file systems.
        fs = "zfs";     # Select the file system to use for the OS (ZFS/btrfs).

        # This partition is mounted on /boot. You do not need to set this
        # option if you use the default value.
        # bootPartition = "/dev/disk/by-label/boot";

        # By default, confkit assumes the system zpool name is the host name,
        # but you can override this behaviour.
        # zfs.zpool = config.networking.hostName;

        # If you are using btrfs, you need to set this option to some value.
        # btrfs.device = "/dev/disk/by-label/nixos";

        # You can also opt-in for /tmp on tmpfs, or even / on tmpfs.
        # tmpOnTmpfs = true;
        # rootOnTmpfs = true;
      };
    };
  };
}
```

You can extend this feature by adding new filesystem-agnostic datasets. For
instance, let’s say you want to extend the server profile with PostgreSQL:

```nix
{ config, lib, pkgs, ... }:

{
  config = lib.mkIf (builtins.elem "server" config.confkit.profile.usage) {
    # Configure PostgreSQL to use a custom data directory.
    services.postgresql = {
      enable = true;
      dataDir = "/persist/postgresql/11";
    };

    fileSystems = {
      # Configure a persistent file system for PostgreSQL data.
      "/persist/postgresql" = pkgs.lib.confkit.mkFs config {
        # Translated to "<zpool>/system/data/postgresql" for ZFS and
        # "subvol=/system/data/todo" for btrfs.
        volumePath = "/system/data/postgresql";

        # These are the default values for other parameters you can pass to
        # mkFs.
        # options = [ "noatime" "nodev" "noexec" "nosuid" ];
        # neededForBoot = false;
      };
    };
  };
}
```

#### Bootloader configuration

To ease the configuration for simple bootloader cases, `confkit` provides a new
`bootloader` feature with higher-level concepts:

```nix
{
  confkit = {
    features = {
      bootloader = {
        enable = true;
        platform = "uefi"; # Can be "uefi" or "bios".
        bootloader = "systemd-boot"; # Can be "grub" or "systemd-boot".
        # device = "/dev/sda"; # Needed when using GRUB.
        # timeout = 1; # <- This is the default value.
      };
    };
  };
}
```

### Added

* [NixOS/Profile] Introduce `confkit.profile`, a module for out-of-the-box
    configuration profiles.
* [NixOS/Info] Introduce `confkit.info`, a configuration module to configure the
    machine name, ID and location.
* [NixOS/Features/Base] Add a `base` feature which make user immutable and use
    Zsh as default shell.
* [NixOS/Features/Bootloader] Add a `bootloader` feature with an out-of-the-box
    bootloader configuration depending on the platform (BIOS/UEFI) and program
    (GRUB/systemd-boot) to use.
* [NixOS/Features/FileSystems] Add a `filesystems` feature which configures base
    system filesystems/subvolumes with ZFS/btrfs. It is also possible to
    opt-in for a root on tmpfs by setting
    `confkit.features.filesystems.rootOnTmpfs` to true. In this case,
    per-application filesystems are configured and mounted under `/persist`.
    Configuration profiles from `confkit.profile` are aware of these options.
* [NixOS/Features/Intel] Add an `intel` feature which currently enables CPU
    microcode updates.
* [NixOS/Features/ZFS] Add a `zfs` feature which enables auto-snapshotting,
    auto-scrubbing and install Sanoid/Syncoid.
* [Zsh/Rust] Add `cicl` to install from the current path a statically-linked
    binary, using the `x86_64-unknown-linux-musl` target like in `cbl`.

### Changed

* **BREAKING**: [Zsh/Elixir] Update Distillery aliases for use with Distillery
    2.1+. This means `mrl[n|p|s|c|ca]` are now `mdrl[n|p|s|c|ca]`—note the
    added `d`—and call `mix distillery.release*`. An `mrl` alias has been kept
    for use with the built-in releases from Elixir 1.9+.

### Removed

* [NixOS] Drop support for NixOS 19.09.
* [NixOS/fonts] Remove Symbola since it has an unfree license.

### Fixed

* [NixOS/Features/Fonts] Add support for NixOS 20.09 by enabling penultimate
    only on NixOS 20.03.
* [NixOS/Programs/Tmux] Add support for NixOS 20.09 by removing the conditional
    on using `tmux.extraConfig` which was valid for NixOS 20.03 only. This drops
    support for NixOS 19.09.
* [Zsh/Elixir] Remove the `--verbose` flag from `mrl` so it works with the
    built-in `mix release` from Elixir 1.9+.

## [0.0.11] - 2020-10-04

### Added

* [Zsh/Nix] Add aliases for `nixos-container`.

### Changed

* **BREAKING**: [NixOS] Move `confkit.{fonts,shell,utilities}` under
    `confkit.features`.
* **BREAKING**: [NixOS] Move `confkit.{nix,ranger,tmux,vim,zsh}` under
    `confkit.programs`.
* **BREAKING**: [home-manager] Move
    `confkit.{git,gpg,pms,screen,tridactyl,zathura,zsh}` under
    `confkit.programs`.
* **BREAKING**: [NixOS & home-manager] Replace `confkit.keyboard.bepo` by
    `confkit.keyboard.layout`, which can for now be set to `null` or `"bépo"`.
* [Zsh/direnv] Do not setup the shell hook as using the `programs.direnv`
    options from `home-manager` is now preferred.
* [Zsh/direnv] Make `dl` generic and straightforward by listing allowed `.envrc`
    directly from `$HOME/.local/share/direnv/allow`.
* [Zsh/direnv] Update `nixify` to just `use nix` in the project `.envrc`. Please
    use [`nix-direnv`](https://github.com/nix-community/nix-direnv) to enable
    cached shells globally.

### Removed

* [Zsh/direnv] Remove `drs` and `dcl` aliases which are now obsolete.

## [0.0.10] - 2020-08-30

### Added

* [NixOS/fonts] Add the option `confkit.fonts.enable` to enable a default
    configuration for fonts. This includes additional fonts from which you can
    opt-out by setting `confkit.fonts.installFonts` to `false`.
* [Zsh/Git] Add `gi` for `git init` and `gsa` for `git submodule add`.
* [Zsh/Git] Add more aliases for `hub` (see `zsh/git.zsh` for the full list).
* [Zsh/Rust] Add `cic` to install from the current path.
* [Zsh/Rust] Add `crr` for `cargo run --release`.
* [Zsh/Rust] Add `ce[r]` for `cargo embed [--release]`.

### Changed

* **BREAKING**: [Zsh/aliases] `e` Now opens the current directory with `codium`
    instead of `code`.
* **BREAKING**: [ranger/*] `E` now opens the current directory with `codium`
    instead of `code`.
* [home-manager/screen] Install `screen` when enabling the module.
* [Zsh/FreeBSD] Remove Tmux exclusion from `pma`.
* [Zsh/Rust] Update `cs` and `csr` to the new `cargo-binutils` interface.
* [Example] Reorganise the file layout and the sections inside the files.
* [Example] Use Chrony to sync the time instead of the NTP reference
    implementation.

## [0.0.9] - 2020-07-17

### Highlights

The way `confkit` modules and files are imported in the configuration has been
completely reworked to behave like a NixOS or `home-manager` module. This will
enable more fine-grained control about what `confkit` adds to your configuration
thanks to new options.

Starting this version, `confkit` provides a NixOS module in `confkit/nixos` and
a `home-manager` module in `confkit/home-manager`, adding `confkit.*` options to
your configurations. Each configuration module need to be enable by setting
`confkit.<module>.enable = true;` in your configuration. Furthermore, the old
`confkit.*` modules and the `confkit.file` function have been removed in favor
of the new configuration modules.

For instance, if you had a NixOS configuration like this:

```nix
let
  confkit = import ../../confkit;
in

{
  # With this method you had no control about what a module includes: it is
  # there or not.
  imports = with confkit.modules; [
    environment
    nix
    tmux
    utilities
    vim
    zsh
  ];

  # Some modules already provided a configuration option to change the
  # keybindings, but adding these to programs.<module>, which is not clear.
  programs.tmux.useBepoKeybindings = true;
  programs.vim.useBepoKeybindings = true;

  # Some configuration, yet available in confkit, was not available through a
  # module. It instead relied on manual import by the end user, like for the
  # ranger configuration.
  environment = {
    etc = {
      "ranger/rc.conf".source = confkit.file "ranger/bepo_rc.conf";
      "ranger/scope.sh".source = "${pkgs.ranger}/share/doc/ranger/config/scope.sh";
    };

    variables = {
      # Only use /etc/ranger/rc.conf and ~/.config/ranger/rc.conf
      RANGER_LOAD_DEFAULT_RC = "FALSE";
    };
  };
}
```

You have to update it to:

```nix
{
  # Now you just need to import the confkit NixOS module.
  imports = [ ../../confkit/nixos ];

  # You can then enable and configure confkit configuration modules.
  confkit = {
    nix.enable = true;
    ranger.enable = true; # New module, yay!
    shell.enable = true;  # environment has been renamed to shell.
    tmux.enable = true;
    utilities.enable = true;
    vim.enable = true;
    zsh.enable = true;

    # If you are typing with the BÉPO layout, you can enable optimised
    # keybindings for several tools in one line. It currently applies to ranger,
    # Tmux and Vim. You can also configure this for individual tools by doing
    # vim.bepo = true; for instance.
    keyboard.bepo = true;
  };
}
```

Configuration related to user homes is provided as a `home-manager` module. If
you were writing this:

```nix
let
  confkit = ../../confkit;
in

{
  # Standard module import.
  imports = with confkit.modules; [ git ];

  # Lots of confkit.file linked manually.
  home.file = {
    # These are Zsh plugins.
    ".zsh/aliases.zsh".source = confkit.file "zsh/aliases.zsh";
    ".zsh/git.zsh".source = confkit.file "zsh/git.zsh";
    ".zsh/imagemagick.zsh".source = confkit.file "zsh/imagemagick.zsh";
    ".zsh/nix.zsh".source = confkit.file "zsh/nix.zsh";

    # Zsh themes.
    ".zsh-custom/themes/bazik.zsh-theme".source = confkit.file "zsh/themes/bazik.zsh-theme";

    # Some GPG configuration with manual concatenation.
    ".gnupg/gpg.conf".text = ''
        default-key <some fingerprint>
      '' + readFile (confkit.file "misc/gpg.conf");
  };

  xdg.configFile = {
    "pms/pms.conf".source = confkit.file "misc/pms_bepo.conf";
    "zathura/zathurarc".source = confkit.file "misc/zathurarc_bepo";
    "tridactyl/tridactylrc".text =
      readFile (confkit.file "misc/tridactylrc_bepo")
      + "\nset editorcmd ${pkgs.emacs}/bin/emacsclient --create-frame";
  };

  programs.git = {
    userName = "John Doe";
    userEmail = "john.doe@example.com";
    # Redundancy for the fingerprint.
    signing.key = "<some fingerprint>";
  };

  # Some boilerplate.
  programs.zsh = {
    enable = true;
    initExtra = readFile (confkit.file "zsh/config/home_init.zsh");

    oh-my-zsh = {
      enable = true;

      custom = "$HOME/.zsh-custom";
      theme = "bazik";

      plugins = [
        "git"
        "nix-shell"
        "sudo"
      ];
    };
  };
}
```

You have to update it to:

```nix
{
  imports = [ ../../confkit/home-manager ];

  confkit = {
    # The home-manager module provides an identity attribute set to gather
    # information that can be used by other modules.
    identity = {
      name = "John Doe";               # Used by confkit.git.
      email = "john.doe@example.com";  # Used by confkit.git.
      gpgKey = "<some fingerprint>";   # Used by confkit.git and confkit.gpg.
    };

    # Like in the system configuration, you now have a switch to select
    # BÉPO-optimised keybindings here. It currently applies to pms, Zathura and
    # Tridactyl.
    keyboard.bepo = true;

    git.enable = true;
    gpg.enable = true;
    pms.enable = true;
    zathura.enable = true;

    tridactly = {
      enable = true;
      editor = "${pkgs.emacs}/bin/emacsclient --create-frame";
    };

    zsh = {
      enable = true;
      ohMyZsh = true;

      # Manual confkit.file calls are replaced by a plugin list.
      plugins = [ "aliases" "git" "imagemagick" "nix" ];
    };
  };

  # nix-shell and sudo are imported confkit, just add the other ones.
  programs.zsh.oh-my-zsh.plugins = [ "git" ];
}
```

### Added

* [NixOS/ranger] Add the option `confkit.ranger.enable` to install `ranger` with
    a configuration. You can use bindings optimised for BÉPO keyboards by
    setting `confkit.ranger.bepo = true;`.
* [NixOS/keyboard] Add the option `confkit.keyboard.bepo` to enable
    BÉPO-optimised keybindings by default in all modules supporting it.
* [home-manager/identity] Add the `confkit.identity` attribute set to define
    globally your `name`, `email` and `gpgKey` so they can be used by other
    configuration modules. Now the Git and GPG modules are using it.
* [home-manager/GPG] Add the option `confkit.gpg.enable` to install the GPG
    configuration from `confkit`.
* [home-manager/pms] Add the option `confkit.pms.enable` to install `pms` with a
    configuration. As there is only a configuration for BÉPO keyboards at the
    time, it is also mandatory to set `confkit.pms.bepo = true;`.
* [home-manager/screen] Add the option `confkit.screen.enable` to install a
    basic configuration for `screen`, just setting the `termcapinfo`.
* [home-manager/Tridactyl] Add the option `confkit.tridactyl.enable` to install
    the configuration for Tridactyl. As there is only a configuration for BÉPO
    keyboards at the time, it is also mandatory to set `confkit.tridatctyl.bepo
    = true;`.
* [home-manager/Zathura] Add the option `confkit.zathura.enable` to install
    Zathura with a configuration. You can use bindings optimised for BÉPO
    keyboards by setting `confkit.zathura.bepo = true;`.
* [home-manager/Zsh] Add the option `confkit.zsh.enable` to enable Zsh and Oh My
    Zsh with a configuration. Plugins from `confkit/zsh` can be enabled through
    the `confkit.zsh.plugins` configuration option.
* [home-manager/keyboard] Add the option `confkit.keyboard.bepo` to enable
    BÉPO-optimised keybindings by default in all modules supporting it.
* [Zsh/Xen] Add aliases for Xen.

### Changed

* **BREAKING**: [Nix] Convert to a NixOS / home-manager module system. All
    modules now need to be enabled by setting `confkit.<module>.enable = true;`.
    These new configuration options are made available by importing
    `confkit/nixos` or `confkit/home-manager`.
* **BREAKING**: [NixOS/environment] Rename to shell.
* **BREAKING**: [NixOS/shell] Do not pre-build the configuration when running
    `nors`. The previous behaviour is now usable through the `bnors` alias,
    available in the Nix Zsh plugin, by adding `confkit.zsh.plugins = [ "nix"
    ];` to your home configuration.
* **BREAKING**: [home-manager/Zsh] Make Oh My Zsh an opt-in through
  `confkit.zsh.ohMyZsh`.
* **BREAKING**: [Zsh/Aliases] `oc` and `ocd` now expect the configuration to be
    in `/config` instead of `~/config`.
* **BREAKING**: [Zsh/Nix] Do not pre-build the configuration when running
    `snors`. The previous behaviour is usable through the `sbnors` alias.
* [NixOS/shell] Bring in `nic{,l,a,r,u}` aliases from `confkit/zsh/nix.zsh`.
* [NixOS/Zsh] Enable syntax highlighting.
* [home-manager/Git] Make `programs.git.extraConfig` more overridable.
* [home-manager/Git] Enable commit signing by default only when the confkit GPG
    module is enabled.
* [home-manager/Zsh] Make the prompt work without Oh My Zsh.
* [home-manager/root] Use the `confkit.zsh` module.
* [Example] Simplify and update the example.
* [Example] Use the `home-manager` NixOS module.

### Removed

* **BREAKING**: [Nix] Remove the `confkit.modules.*` modules from
    `confkit/default.nix` since they are not needed for the new module system.
* **BREAKING**: [Nix] Remove the `confkit.file` function from
    `confkit/default.nix` since all installed files are now handled by the new
    configuration options from the NixOS and `home-manager` modules.
* **BREAKING**: [GPG] Remove `misc/gpg.conf` since it has been converted to a
    Nix module in `home-manager/modules/gpg.nix`.
* [Zsh/config/init.zsh] Remove as the minimum needed has been integrated in the
    `confkit.zsh` NixOS module.
* [Zsh/config/macos.zsh] Remove as it has been integrated in the `confkit.zsh`
    NixOS/nix-darwin module.

## [0.0.8] - 2020-06-14

### Added

* [Nix/Tmux] Add the `programs.tmux.useBepoKeybindings` option to opt-in for
    BÉPO-optimised keybindings.
* [Zsh/Elixir] Add `mck` for `mix check`.
* [ranger/bepo] Add `\.` for `fusermount -u %s`.
* [ranger] Add a QWERTY/AZERTY configuration, derived from both the default
    `rc.conf` and the BÉPO configuration from `confkit`.

### Changed

* **BREAKING**: [Nix/Environment] Do not create `/run/user/0` before to rebuild
    in `nors`.
* **BREAKING**: [Zsh/Nix] Do create `/run/user/0` before to rebuild in `snors`.
    This behaviour was here for a personal `TMPDIR` configuration, which I do
    not need anymore. Removing this also follows my will to avoid personal
    configuration in `confkit`.
* **BREAKING**: [ranger] Make the BÉPO configuration on par with the
    QWERTY/AZERTY one, mostly by adding and converting new shortcuts from
    upstream `rc.conf`. One notable change : `<ENTER>` now behaves as `r`,
    opening directories and files. Renaming from scratch is done with `hé` (like
    `cw` in the standard one).
* **BREAKING**: [Tmux] Remap the pane navigation keybindings for QWERTY/AZERTY.
    The previous one was optimised for BÉPO. The BÉPO keybindings are now in
    `tmux_bepo.conf`.

### Removed

* [Tmux] Remove the Tmux 2.3 configuration.

## [0.0.7] - 2020-05-06

### Added

* [Zsh/Aliases] Add `sra` for `sudo ranger`.
* [ranger/bepo] Add `fa` and `fx` to archive and extract with tar.
* [ranger/bepo] Add `fc`, `fdd` and `fdk` to compress with `xz -9` and
    decompress in-place or keeping the compressed file.
* [ranger/bepo] Add `fz` and `fdz` to archive and extract with zip.

### Changed

* [Zsh/ZFS] Set `reservation=1G` when creating a pool with `zpcc`.
* [Zsh/ZFS] Set `ashift=12` when creating a pool with `zpcc`.
* [Zsh/ZFS] Add a `recordsize` column to `zl2`.

### Removed

* [Nix/Utilities] Comment out `vulnix` since one of its dependencies
    (`python-ZODB`) is broken on NixOS 20.03.

### Fixed

* [Nix/tmux] Add support for NixOS 20.03 by using `tmux.extraConfig`. NixOS
    19.09 is still supported.

### Security

* [Nix/root] Security : Do not use external dependencies.

## [0.0.6] - 2020-01-27

### Added

* [Nix/Utilities] Add `vulnix`, a utility to look for vulnerable packages in the
    Nix store.
* [Nix/Utilities] Add `colordiff`, `dnsutils`, `file`, `ffmpeg`, `inxi`, `jq`,
    `lshw`, `parted`, `pciutils`, `qpdf`, `smartmontools`, `telnet`,
    `traceroute` and `usbutils`.
* [Zsh/Aliases] Add the `random-string <num_chars>` function.
* [Zsh/Aliases] Add `wn` for `watch -n 1 nmcli`.
* [Zsh/Docker] Add start / stop aliases.
* [Zsh/Docker] Add `--sig-proxy=false` to the `docker attach` alias.
* [Zsh/Docker] Add volume management aliases.
* [Zsh/Git] Add setup and aliases for `hub`, the GitHub CLI.
* [Zsh/Nix] Add aliases to diff the package list before (configuration) updates.
* [Zsh/ZFS] Add `zl2` as a `zfs list` alias with different options than `zl`.
* [Zsh/ZFS] Add aliases for `sudo` operations.
* [Zsh/ZFS] Add aliases for `watch` operations.
* [Zsh/ZFS] Add more `zpool` aliases.
* [ranger/bepo] Add `È` to edit as root.
* [ranger/bepo] Add `gt` to go to `/tmp`.

### Changed

* **BREAKING**: [Zsh/direnv] Make `dl` look at `~/Informatique` instead of
    `~/Programmes` and add a comment to make clear it is provided as an example.
* **BREAKING**: [ranger/bepo] Open the current directory with Emacs on `e`.
* [Nix/Environment] Create the `$TMPDIR` before to rebuild in `nors`.
* [Zsh/Nix] Create the `$TMPDIR` before to rebuild in `snors`.
* [Zsh/Rust] Change `cia`: remove `cargo-vendor`, `cargo-geiger` and
    `cargo-audit`, add `cargo-crev`.
* [Tmux] Use the color 231 instead of 15 for white to avoid issue with terminal
    theme switches.

### Fixed

* [Zsh/Aliases] `gmod` and `gmodg` now work as expected, setting 644 for files.

## [0.0.5] - 2019-05-05

### Added

* [Nix/Utilities] Add some useful system packages.
* [Zsh/dev] Add aliases to start-stop a local MongoDB instance.
* [Zsh/Django] Add aliases for Django.
* [Zsh/ImageMagick] Add functions for working with ImageMagick.
* [Zsh/Rust] Add `cs` and `csr` for `cargo size [--release] --bin`.
* [Zsh/ZFS] Add `zlk` and `zulk` for `zfs [un]load-key`.
* [Zsh/ZFS] Add a few aliases for `zpool`.
* [pms] Add a pms configuration with BÉPO keybindings.
* [ranger/bepo] Add an alias (`\u`) to mount using `udisksctl`.
* [tridactyl] Add basic BÉPO keybindings.
* [Zathura] Add a configuration for BÉPO.

### Changed

* **BREAKING**: [Zsh/Aliases] Change `oc` and `ocd` to use `~/config` instead of
    `~/config_files`.
* **BREAKING**: [ranger] Rename `ranger/rc.conf` to `ranger/bepo_rc.conf`.
* **BREAKING**: [ranger/bepo] Use `\\` to unmount as user, `\!` as root.
* [Nix/Tmux] Install tmuxinator automatically.
* [Zsh/dev] Update `pgst` to put the socket in $PGDATA.
* [Zsh/Rust] Add cargo-generate and cargo-binutils installation to `cia`.

### Fixed

* [Tmux] Make the configuration compatible with Tmux 2.9.

## [0.0.4] - 2019-02-02

### Added

* [Nix/Vim] Add the `programs.vim.useBepoKeybindings` option.
* [Zsh/dev] Introduce a module for developer-focused aliases and functions:
    * PostgreSQL aliases,
    * Shortcut to disable formatting locally in VSCode,
    * Certificate generation.
* [Zsh/Aliases] Add `ra` for `ranger`.
* [Zsh/Aliases] Add `ec[c|t]` for `emacsclient [-c|-nw]`.
* [Zsh/Elixir] Add `mcvf` pour `mix compile --verbose --force`.
* [Scripts/open-editor] Add a script to open an editor. Tries Emacs, Vim, nano,
    ee and vi.
* [Vim] Add BÉPO mappings.
* [Vim] Use `<C-l>` to center the cursor.
* [Tmux] Add session management commands.
* [ranger] Add a ranger configuration.

### Changed

* **BREAKING**: [Zsh/zshrc] Automatically choose the editor in the out-of-Nix
    system `zshrc`. The default editor is Emacs, using the daemon. If it is not
    available or the daemon is not started, falls back to vim, then nano, then
    ee, then vi. For this to work, `scripts/open-editor` must be installed in
    `/usr/bin`.
* **BREAKING**: [Zsh/Aliases] Use Emacs to edit the configuration.
* **BREAKING**: [Zsh/Aliases] Move PostgreSQL aliases to the `dev` module.
* **BREAKING**: [Tmux] Update the pane navigation to be a bit more Vim-like.
    * Use `C-<c,t,s,r>` to move between panes and `C-<v/q,n>` to move between
      windows.
* [Zsh/Elixir] Update the Nerves aliases to push firmwares.

### Removed

* **BREAKING**: [Nix/xserver] Remove common configuration.

### Fixed

* [Zsh/Git] Make `gclean` avoid cleaning `.direnv/` if it is not at the root.

## [0.0.3] - 2019-01-02

### Added

* [Zsh/Nix] Add s-prefixed aliases to sudo `nic*` and `nors`.

### Changed

* [Example] Enhance the configuration.

## [0.0.2] - 2019-01-01

### Changed

* Enhance the NixOS configuration example.

### Fixed

* Fix NixOS compatibility issues.

## [0.0.1] - 2018-12-30

### Added

* Extraction from my personal configuration framework.

[develop-26.11]: https://github.com/ejpcmac/confkit/compare/stable-26.11...develop-26.11
[stable-26.11]: https://github.com/ejpcmac/confkit/compare/release-26.11...stable-26.11
[release-26.11]: https://github.com/ejpcmac/confkit/compare/stable-26.05...release-26.11
[stable-26.05]: https://github.com/ejpcmac/confkit/compare/release-26.05...stable-26.05
[release-26.05]: https://github.com/ejpcmac/confkit/compare/stable-25.11...release-26.05
[stable-25.11]: https://github.com/ejpcmac/confkit/compare/release-25.11...stable-25.11
[release-25.11]: https://github.com/ejpcmac/confkit/compare/stable-25.05...release-25.11
[stable-25.05]: https://github.com/ejpcmac/confkit/compare/release-25.05...stable-25.05
[release-25.05]: https://github.com/ejpcmac/confkit/compare/stable-24.11...release-25.05
[stable-24.11]: https://github.com/ejpcmac/confkit/compare/release-24.11...stable-24.11
[release-24.11]: https://github.com/ejpcmac/confkit/compare/stable-24.05...release-24.11
[stable-24.05]: https://github.com/ejpcmac/confkit/compare/release-24.05...stable-24.05
[release-24.05]: https://github.com/ejpcmac/confkit/compare/v0.0.20...release-24.05
[0.0.20]: https://github.com/ejpcmac/confkit/compare/v0.0.19...v0.0.20
[0.0.19]: https://github.com/ejpcmac/confkit/compare/v0.0.18...v0.0.19
[0.0.18]: https://github.com/ejpcmac/confkit/compare/v0.0.17...v0.0.18
[0.0.17]: https://github.com/ejpcmac/confkit/compare/v0.0.16...v0.0.17
[0.0.16]: https://github.com/ejpcmac/confkit/compare/v0.0.15...v0.0.16
[0.0.15]: https://github.com/ejpcmac/confkit/compare/v0.0.14...v0.0.15
[0.0.14]: https://github.com/ejpcmac/confkit/compare/v0.0.13...v0.0.14
[0.0.13]: https://github.com/ejpcmac/confkit/compare/v0.0.12...v0.0.13
[0.0.12]: https://github.com/ejpcmac/confkit/compare/v0.0.11...v0.0.12
[0.0.11]: https://github.com/ejpcmac/confkit/compare/v0.0.10...v0.0.11
[0.0.10]: https://github.com/ejpcmac/confkit/compare/v0.0.9...v0.0.10
[0.0.9]: https://github.com/ejpcmac/confkit/compare/v0.0.8...v0.0.9
[0.0.8]: https://github.com/ejpcmac/confkit/compare/v0.0.7...v0.0.8
[0.0.7]: https://github.com/ejpcmac/confkit/compare/v0.0.6...v0.0.7
[0.0.6]: https://github.com/ejpcmac/confkit/compare/v0.0.5...v0.0.6
[0.0.5]: https://github.com/ejpcmac/confkit/compare/v0.0.4...v0.0.5
[0.0.4]: https://github.com/ejpcmac/confkit/compare/v0.0.3...v0.0.4
[0.0.3]: https://github.com/ejpcmac/confkit/compare/v0.0.2...v0.0.3
[0.0.2]: https://github.com/ejpcmac/confkit/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/ejpcmac/confkit/releases/tag/v0.0.1
