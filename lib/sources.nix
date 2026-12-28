# The sources of the distro and its inputs, for the store of a machine and of the ISO. Whatever is
# listed here is fetched by everyone who builds a machine, so the private window of the chat is not:
# modules/desktop/chat.nix adds it where it is wanted.
{ lib, distroFlake }:

[ distroFlake.outPath ]
++ map (input: input.outPath) (lib.attrValues (removeAttrs distroFlake.inputs [ "strix-app-pc" ]))
