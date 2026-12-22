# What the machine itself needs looked after.
{
  imports = [
    ./detect.nix
    ./firmware.nix
    ./kernel.nix
    ./memory.nix
    ./nvidia.nix
    ./thermal.nix
    ./usb.nix
  ];
}
