#!/usr/bin/env bash
# Holy Wood installer: system services. Sourced after common.sh.
# Nothing is started that would change the running system under the user (no display manager is
# started mid-install, no network manager replaces another one), and every service enabled here
# is recorded in ~/.local/state/holy-wood/services.added for uninstall.sh.

# is-system-running exits non-zero for "degraded", which is still a running systemd.
systemd_running() { [[ -d "$SYSROOT/run/systemd/system" ]] && [[ "$(systemctl is-system-running 2> /dev/null)" =~ ^(degraded|starting|running)$ ]]; }

svc_enabled() { systemctl is-enabled --quiet "$1" 2> /dev/null; }

svc_enable() { # unit now(0|1) why
  local unit=$1 now=$2 why=$3 args=(systemctl enable)
  if svc_enabled "$unit"; then ok "$unit already enabled"; return 0; fi
  ((now)) && args+=(--now)
  run_root "$why" "${args[@]}" "$unit" || return 1
  state_add_line services.added "$unit"
  note_done "enabled $unit"
}

services_network() {
  local other u
  for u in systemd-networkd.service dhcpcd.service connman.service iwd.service netctl.service wicd.service; do
    svc_enabled "$u" && other+="${other:+, }$u"
  done
  if svc_enabled NetworkManager.service; then ok "NetworkManager enabled"; return 0; fi
  if [[ -n "${other:-}" ]]; then
    warn "networking is managed by $other; the shell's Wi-Fi panel needs NetworkManager"
    warn "running both fights over the interfaces, and switching mid-install can drop this connection"
    if ask_explicit "Enable NetworkManager at next boot (you disable $other yourself afterwards)?"; then
      svc_enable NetworkManager.service 0 "enable NetworkManager (takes effect at next boot)"
      note_pending "disable $other before rebooting, or the two will fight over the network"
    else
      note_pending "NetworkManager not enabled: the Wi-Fi panel stays empty until it runs"
    fi
    return 0
  fi
  svc_enable NetworkManager.service 1 "enable and start NetworkManager (Wi-Fi panel)"
}

services_bluetooth() {
  if compgen -G "$SYSROOT/sys/class/bluetooth/hci*" > /dev/null; then
    svc_enable bluetooth.service 1 "enable and start Bluetooth (Bluetooth panel)"
  else
    note_skip "bluetooth.service: no Bluetooth adapter found"
  fi
}

services_power() {
  local u
  for u in tlp.service auto-cpufreq.service tuned.service; do
    if svc_enabled "$u"; then
      warn "$u is enabled; it conflicts with power-profiles-daemon, which the Power Profiles panel uses"
      note_pending "Power Profiles panel: disable $u to let power-profiles-daemon manage profiles"
      return 0
    fi
  done
  # D-Bus activated: nothing to enable, but a mask would hide the panel's profiles.
  if [[ "$(systemctl is-enabled power-profiles-daemon.service 2> /dev/null)" == masked ]]; then
    note_pending "power-profiles-daemon is masked: unmask it for the Power Profiles panel"
  else
    ok "power-profiles-daemon available (started on demand)"
  fi
}

# SDDM: enabled for the next boot, never started now (that would switch the console away).
services_sddm() {
  local current
  current=$(readlink "$SYSROOT/etc/systemd/system/display-manager.service" 2> /dev/null || true)
  current=${current##*/}
  if [[ "$current" == sddm.service ]]; then ok "SDDM is the display manager"; return 0; fi
  if [[ -n "$current" ]]; then
    say "  display manager in use: $current. The 'Holy Wood' session is listed by any display manager"
    say "  that reads /usr/share/wayland-sessions, so it can stay."
    if ask_explicit "Switch the display manager from ${current%.service} to SDDM (at next boot)?"; then
      run_root "disable $current" systemctl disable "$current" || return 1
      svc_enable sddm.service 0 "enable SDDM (at next boot)"
      note_pending "previous display manager $current disabled; re-enable it with: sudo systemctl enable $current"
    else
      note_skip "kept $current as the display manager"
    fi
    return 0
  fi
  svc_enable sddm.service 0 "enable SDDM, the graphical login (starts at next boot)"
}

services_gamemode_group() {
  getent group gamemode > /dev/null || return 0
  if [[ " $(id -nG) " == *" gamemode "* ]]; then ok "$ME is in the gamemode group"; return 0; fi
  if ask "Add $ME to the gamemode group (GameMode can renice games without a password prompt)?" y; then
    run_root "add $ME to the gamemode group" gpasswd -a "$ME" gamemode && note_pending "log out and in again for the gamemode group to apply"
  fi
  return 0
}
