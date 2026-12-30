# The only place where the distro name is written down.
# Everything else derives from it. Renaming means changing this file only.
rec {
  # Display name for people: os-release, user interface. The word in the boot menu, the splash and
  # the login is a drawing (packages/theme-engine/src/mark), as the mark is.
  name = "Strix";

  # Technical name: packages, programs, services, NixOS options, folders,
  # file system label. Lowercase letters, digits and hyphens only.
  id = "strix";

  # The line under the wordmark: boot menu, about page.
  motto = "nocte vigilat";

  # The assistant of the desktop, until the service behind its chat gives another name. In the code it is
  # the assistant or the butler, never this.
  assistant = "Quill";

  # Prefix for D-Bus names (D-Bus requires a reversed domain).
  dbus = "org.${id}";
}
