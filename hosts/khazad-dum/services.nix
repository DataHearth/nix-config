{ config, pkgs, ... }:
{
  services = {
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      # The default allows 48000 only, so Spotify Lossless (44.1 kHz) is
      # resampled.
      extraConfig.pipewire."10-clock-rates"."context.properties"."default.clock.allowed-rates" = [
        44100
        48000
      ];
    };

    power-profiles-daemon.enable = true;
    thermald.enable = true;

    fprintd.enable = true;

    tailscale = {
      enable = true;
      useRoutingFeatures = "client";
      openFirewall = true;
      # tailscale-dns in network.nix owns tailscale0's resolver; the tailnet
      # global nameserver would otherwise fight it every netmap update.
      extraSetFlags = [ "--accept-dns=false" ];
    };

    udisks2.enable = true;
    fwupd.enable = true;
  };

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  security = {
    rtkit.enable = true;

    pam.services = {
      # Empty entry is enough: it registers the PAM stack hyprlock needs for
      # password + fingerprint unlock.
      hyprlock = { };

      # pam_fprintd is `sufficient` and sits before pam_gnome_keyring, so a
      # fingerprint login ends the stack without a password and the keyring
      # stays locked.
      login.fprintAuth = false;

      # Skip the fingerprint prompt for sudo while on AC, falling straight through
      # to the password prompt. Evaluated live at every sudo via pam_exec: on AC
      # the guard exits 0 and success=1 jumps over the fprintd line; on battery it
      # exits non-zero and default=ignore leaves fingerprint auth in place.
      sudo.rules.auth.gate-fprint-on-ac = {
        order = config.security.pam.services.sudo.rules.auth.fprintd.order - 1;
        control = "[success=1 default=ignore]";
        modulePath = "${pkgs.pam}/lib/security/pam_exec.so";
        args = [
          "quiet"
          (toString (
            pkgs.writeShellScript "sudo-fprint-ac-guard" ''
              # exit 0 = on AC power -> PAM skips the fingerprint line (password prompt)
              # exit 1 = on battery -> fingerprint stays enabled
              #
              # Reads with the `read` builtin rather than cat: pam_exec hands the
              # script the PAM environment, which at auth time has no PATH at all,
              # so any external command silently fails. An unqualified `cat` here
              # made every branch fall through to `exit 1`, which looks like correct
              # battery behaviour and quietly disables the AC skip.
              for ps in /sys/class/power_supply/*; do
                read -r type < "$ps/type" || continue
                [ "$type" = "Mains" ] || continue
                read -r online < "$ps/online" || continue
                [ "$online" = "1" ] && exit 0
              done
              exit 1
            ''
          ))
        ];
      };
    };
  };
}
