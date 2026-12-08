{
  imports = [
    ./lib/extend-stdlib.nix
    ../common/keyboard.nix
    ./modules/features
    ./modules/info
    ./modules/profile
    ./modules/programs
    ./modules/zfs.nix
  ];
}
