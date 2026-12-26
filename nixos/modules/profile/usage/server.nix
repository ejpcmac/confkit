####### Configuration profile for servers ######################################
##                                                                            ##
## * Enable OpenSSH with password authentication disabled                     ##
## * Enable mosh                                                              ##
## * Install dix, to diff system generations                                  ##
## * Install lzop and mbuffer (to make them available for a remote syncoid)   ##
##                                                                            ##
################################################################################

{ config, lib, pkgs, ... }:

let
  inherit (lib) mkDefault mkIf optionals;
  fs = config.confkit.features.fileSystems;
  zfs = config.confkit.features.zfs;
in

{
  config = mkIf (builtins.elem "server" config.confkit.profile.usage) {

    ########################################################################
    ##                            File systems                            ##
    ########################################################################

    confkit.zfs.datasets = mkIf (fs.enable && fs.rootOnTmpfs) {
      "system/data/ssh".mountpoint = "/persist/ssh";
    };

    ########################################################################
    ##                              Services                              ##
    ########################################################################

    services = {
      openssh = {
        enable = mkDefault true;

        settings = {
          PasswordAuthentication = mkDefault false;
        };

        hostKeys = mkIf fs.rootOnTmpfs (mkDefault [
          {
            path = "/persist/ssh/ssh_host_mldsa44_ed25519_key";
            type = "mldsa44-ed25519";
          }

          { path = "/persist/ssh/ssh_host_ed25519_key"; type = "ed25519"; }
          { path = "/persist/ssh/ssh_host_rsa_key"; type = "rsa"; bits = 4096; }
        ]);
      };
    };

    ########################################################################
    ##                               Programs                             ##
    ########################################################################

    programs = {
      mosh.enable = mkDefault true;
    };

    ########################################################################
    ##                          System packages                           ##
    ########################################################################

    environment.systemPackages = with pkgs; [
      dix
    ] ++ optionals zfs.enable [
      # Syncoid expect these tools to be in PATH for remote accesses.
      lzop
      mbuffer
    ];
  };
}
