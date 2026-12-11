# The hardware of this machine, as nixos-facter found it (facter.json). The drivers and what else
# the machine needs follow from it. After new hardware, a graphics card say,
# `sudo @distroId@-hardware scan` looks again.
{
  hardware.facter.reportPath = ./facter.json;
}
