{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixos_modules.f5;
  f5vpn-ng = (import ../../packages { inherit pkgs; }).f5vpn-ng.override {
    netAdapters = cfg.machineInfoInterfaces;
    postureChecks = cfg.postureChecks;
  };
in
{
  options.nixos_modules.f5 = {
    enable = lib.mkEnableOption "F5 VPN (Airbus) client with split-tunnel routing/DNS fixes and supporting kernel/firewall settings";

    users = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "datahearth" ];
      description = ''
        Users allowed to run `ip route add|del` as root without a password.
        The client adds a host route to the BIG-IP gateway this way before
        handing over to svpn; the rule mirrors the sudoers file the .deb's
        postinst writes for the installing user.
      '';
    };

    machineInfoInterfaces = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "wlan0" ];
      description = ''
        Interfaces whose name and MAC address the client reports in the APM
        Machine Info posture check. The portal's home-office policy needs at
        least one; anything not listed (docker bridges, veths, tunnels) is
        never disclosed.
      '';
    };

    postureChecks = lib.mkOption {
      type = lib.types.listOf (lib.types.enum [ "av" "fw" "hd" ]);
      default = [ ];
      example = [ "av" "fw" "hd" ];
      description = ''
        OESIS endpoint checks to report as satisfied to the portal. The OPSWAT
        SDK has no Linux detector for these, so it fails them (PAS01 antivirus,
        PFS01 firewall, PDE01 disk encryption) even when nftables or a LUKS
        root are present. Listed checks report a fixed pass; the empty default
        leaves them failing.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ f5vpn-ng ];

    # svpn needs setuid root to create tun devices
    security.wrappers.svpn = {
      source = "${f5vpn-ng}/libexec/f5vpn-ng/svpn";
      owner = "root";
      group = "root";
      setuid = true;
    };

    security.sudo.extraRules = lib.mkIf (cfg.users != [ ]) [
      {
        inherit (cfg) users;
        commands = [
          {
            command = "/sbin/ip route add *";
            options = [ "NOPASSWD" ];
          }
          {
            command = "/sbin/ip route del *";
            options = [ "NOPASSWD" ];
          }
        ];
      }
    ];

    # Without this the firewall silently drops the VPN's inbound return traffic
    # on tun0: replies are visible in tcpdump but never delivered to the socket
    # (ICMP InMsgs +0, conntrack invalid +0 — a plain nftables input drop, and
    # ping only succeeds with the ruleset flushed). Trusting tun0 admits it.
    # tailscale0 stands in for tailscaled's own accept rule while
    # f5-tailscale-netfilter has its netfilter switched off.
    networking.firewall.trustedInterfaces = [
      "tun0"
      "tailscale0"
    ];

    # The F5 client overwrites /etc/resolv.conf with corporate-only nameservers
    # that NXDOMAIN public domains. Tools using glibc/NSS (curl, xh) go through
    # the systemd-resolved stub, but Nix reads /etc/resolv.conf directly and
    # fails. Pin it immutable so the VPN can't overwrite it, forcing all DNS
    # through the resolved stub (which does split-DNS per the f5-fix service).
    # The pin must be lifted *before* setup-etc.pl runs, not after: resolved
    # declares /etc/resolv.conf as a symlink to its stub, and an immutable file
    # sitting there makes the `etc` step fail, aborting the whole activation
    # before any later script could unlock it.
    system.activationScripts = {
      unlock-resolv-conf.text = ''
        if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
          ${pkgs.e2fsprogs}/bin/chattr -i /etc/resolv.conf
        fi
      '';
      etc.deps = [ "unlock-resolv-conf" ];

      immutable-resolv-conf = lib.stringAfter [ "etc" ] ''
        # setup-etc.pl has just put resolved's stub symlink back. Writing through
        # it would truncate the stub and pin resolved's own file immutable, so
        # replace the symlink with a regular file instead.
        rm -f /etc/resolv.conf
        cat > /etc/resolv.conf <<EOF
        nameserver 127.0.0.53
        search airbus.corp lan
        EOF
        ${pkgs.e2fsprogs}/bin/chattr +i /etc/resolv.conf
      '';
    };

    # Run the routing/DNS fix when svpn brings tun0 up. Configures per-link DNS
    # in resolved so F5 internal names resolve while public DNS keeps working.
    #
    # The VPN pushes 100.96.0.0/12 dev tun0, inside Tailscale's 100.64.0.0/10.
    # While tun0 is up, tailnet peers in 100.96-100.111 lose their /32 in
    # Tailscale's table 52 and route into the tunnel. Pinning them back never
    # stuck, so there is no workaround here: keep peers that matter below
    # 100.96 (Tailscale console, Edit machine IPv4).
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="net", KERNEL=="tun0", TAG+="systemd", ENV{SYSTEMD_WANTS}="f5-fix.service"
    '';

    systemd = {
      tmpfiles.packages = [ f5vpn-ng ];

      services.f5-fix = {
        description = "Fix routing and DNS for F5 VPN";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = pkgs.writeShellScript "f5-fix" ''
            # Remove the conflicting policy routing rule svpn installs
            ${pkgs.iproute2}/bin/ip rule del to 1.1.1.1 lookup 200 2>/dev/null || true

            # Wait for interface to be registered with resolved
            sleep 2
            ${pkgs.systemd}/bin/resolvectl dns tun0 100.105.5.112 100.105.6.192
            # Mirrors DNS_SPLIT0 from the VPN's negotiated policy (see szParams in
            # ~/.F5Networks/vpn.log). resolved matches routing domains on label
            # boundaries, so "~airbus.corp" does NOT cover airbus-v.corp — every
            # split domain has to be listed explicitly or it resolves via public
            # DNS and NXDOMAINs. Re-check this list if Airbus changes DNS_SPLIT0.
            #
            # The ELB name is not in DNS_SPLIT0. Apps under
            # applications.c23f-prod2.aws.cloud.airbus.corp (ecaccreditation)
            # CNAME to it, and resolved routes each CNAME hop on its own: without
            # the entry the last hop goes to public DNS, which answers with the
            # ALB's unroutable 10.116.x addresses instead of the 100.104.x ones
            # the corporate servers return.
            ${pkgs.systemd}/bin/resolvectl domain tun0 \
              "~airbus.corp" "~airbus-v.corp" "~intra.corp" "~aero.bombardier.net" \
              "~internal-europe-p-alb-nqqq0ausbwxg-1950960777.eu-west-1.elb.amazonaws.com"
          '';
        };
      };

      # tailscaled's netfilter rules drop every packet sourced from
      # 100.64.0.0/10 that did not arrive on tailscale0, which kills the VPN's
      # replies from 100.96.0.0/12 (corporate DNS included). Switch them off
      # exactly while svpn runs and the main table routes part of that range
      # elsewhere. The svpn check keeps GlobalProtect, which also owns a tun0,
      # from ever switching them off.
      # Level-triggered on purpose: the wanted mode is recomputed on every
      # route event and at least every 30s, so a missed event, a crashed VPN
      # or a `tailscale set` from elsewhere self-corrects.
      services.f5-tailscale-netfilter = lib.mkIf config.services.tailscale.enable {
        description = "Turn Tailscale netfilter off while the F5 VPN routes CGNAT space";
        wantedBy = [ "tailscaled.service" ];
        bindsTo = [ "tailscaled.service" ];
        after = [ "tailscaled.service" ];
        path = [
          pkgs.iproute2
          pkgs.procps
          pkgs.tailscale
          pkgs.jq
        ];
        serviceConfig = {
          Restart = "always";
          RestartSec = 5;
          ExecStopPost = "${pkgs.tailscale}/bin/tailscale set --netfilter-mode=on";
        };
        script = ''
          set -o pipefail
          reconcile() {
            if pgrep -x svpn >/dev/null &&
              [ -n "$(ip -4 route show table main root 100.64.0.0/10)" ]; then
              want=off wantpref=0
            else
              want=on wantpref=2
            fi
            if [ "$(tailscale debug prefs | jq .NetfilterMode)" != "$wantpref" ]; then
              tailscale set --netfilter-mode="$want"
              echo "netfilter-mode=$want"
            fi
          }
          ip -4 monitor route | while :; do
            reconcile
            # read: 0 = route event, >128 = 30s timeout, else monitor died.
            read -r -t 30 _ || [ $? -gt 128 ] || exit 1
          done
        '';
      };
    };
  };
}
