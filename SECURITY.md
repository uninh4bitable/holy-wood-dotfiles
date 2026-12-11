# Security

Report a vulnerability privately through GitHub's *Report a vulnerability* (Security tab of this
repository), not in a public issue. Include the affected file and version and how to reproduce it.

In scope: the installer and its helpers (anything run with `sudo`), the session launcher, the
package contents, the lock screen's PAM configuration, and any way the project could expose
personal data.

What the project guarantees and you can verify:

- Root is used only through `sudo`, per command, each printed with its reason: pacman, enabling
  services, `chsh`, `gpasswd`, and with your explicit consent `/etc/pacman.conf` (backed up) and
  `mkinitcpio -P`. `makepkg` and paru never run as root.
- Nothing is downloaded and executed outside pacman, makepkg and git clones of named
  repositories (no `curl | sh`). AUR packages are checked for a maintainer before building.
- Package signature checking is never changed; the bootloader, kernel parameters and Secure Boot
  are never touched.
- The lock screen authenticates through PAM (`/etc/pam.d/mugen-lock`, marked as a backup file by
  pacman so your edits survive updates).
