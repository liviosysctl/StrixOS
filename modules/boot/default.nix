# Starting the machine: the boot loader, the splash and the way to the login.
{
  imports = [
    ./loader.nix
    ./login.nix
    ./splash.nix
  ];
}
