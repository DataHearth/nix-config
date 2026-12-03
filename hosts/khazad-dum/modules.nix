{
  config,
  lib,
  pkgs,
  ...
}:
{
  programs = {
    hyprland.enable = true;
    dconf.enable = true; # GTK app settings + catppuccin dconf theming
    zsh.enable = true;
  };

  # GNOME desktop session is not used; keep only the supporting plumbing the
  # Hyprland session relies on -- these plus programs.dconf above.
  # (udisks2 is in services.nix, and the xdg portals come from
  # programs.hyprland.)
  security.polkit.enable = true; # for the polkit-gnome agent (systemd.nix)
  services = {
    upower.enable = true; # battery status for the bar / notifications
    # Kept out of greetd.nix so it survives switching display managers;
    # upstream also wires pam `login`, so a TTY login unlocks it too.
    gnome.gnome-keyring.enable = true;
  };

  nixos_modules = {
    # The Yeti's own USB connector is intermittent (see the module): this only
    # ships the `yeti-reset` recovery command and pins autosuspend off, it does
    # not fix the drops.
    blue-yeti.enable = true;

    # F5 VPN (Airbus): client, split-tunnel routing/DNS, firewall, tailnet fix
    f5 = {
      enable = true;
      users = [ "datahearth" ];
      postureChecks = [
        "av"
        "fw"
        "hd"
      ];
    };

    greetd.enable = false;

    # Also owns services.gvfs for trash/mounts and the GTK file chooser.
    nautilus = {
      enable = true;
      users = [ "datahearth" ];
    };

    nix-builder.enable = true;

    nh = {
      enable = true;
      settings.flake = "${config.users.users.datahearth.home}/.config/nix-config";
    };

    # Host-side support for the Claude Desktop "Cowork" agent VM (OVMF firmware
    # at the app's hardcoded path, vhost-vsock, kvm device access).
    claude-desktop-cowork = {
      enable = true;
      users = [ "datahearth" ];
    };
  };

  # Framework 16 fan control. nixpkgs' hardware.fw-fanctrl owns the systemd
  # service (framework_tool drives the EC) and the suspend hook; our config is merged
  # onto fw-fanctrl's shipped defaults, so every stock strategy (lazy, medium,
  # agile, deaf…) stays selectable at runtime with `fw-fanctrl use <name>`.
  # Every curve here holds a flat floor and only ramps above it: anything past
  # ~25% duty is clearly audible on this chassis, and idle temps sit in that range
  # most of the time. On AC the power profile is "performance", so the fans ramp
  # with "stand"; on battery ("power-saver") "lap-cool" is enough. A manual
  # `fw-fanctrl use <name>` overrides the AC/battery selection until
  # `fw-fanctrl reset`.
  hardware.fw-fanctrl = {
    enable = true;
    settings = {
      defaultStrategy = "stand"; # on AC
      strategyOnDischarging = "lap-cool"; # on battery
      strategies = {
        lap-cool = {
          fanSpeedUpdateFrequency = 5; # seconds between duty updates
          movingAverageInterval = 20; # temperature averaging window (seconds)
          speedCurve = [
            {
              temp = 0;
              speed = 15;
            }
            {
              temp = 45;
              speed = 15;
            }
            {
              temp = 50;
              speed = 22;
            }
            {
              temp = 60;
              speed = 45;
            }
            {
              temp = 70;
              speed = 60;
            }
            {
              temp = 80;
              speed = 85;
            }
            {
              temp = 85;
              speed = 100;
            }
          ];
        };
        # On the desk: noise is the priority while idle or lightly loaded, so hold
        # a near-silent floor through 50 °C and stay under the ~25% audible line
        # until 60 °C. Unobstructed airflow lets it wait longer than lap-cool,
        # then ramp hard once real load arrives. The 30 s average keeps short
        # spikes (builds starting, page loads) from making the fans surge.
        stand = {
          fanSpeedUpdateFrequency = 5;
          movingAverageInterval = 30;
          speedCurve = [
            {
              temp = 0;
              speed = 10;
            }
            {
              temp = 50;
              speed = 10;
            }
            {
              temp = 60;
              speed = 25;
            }
            {
              temp = 68;
              speed = 55;
            }
            {
              temp = 75;
              speed = 85;
            }
            {
              temp = 80;
              speed = 100;
            }
          ];
        };
        # Silence over thermals: fans fully off below 50 °C and inaudible to ~65 °C,
        # accepting that sustained load heat-soaks the chassis and clocks down
        # sooner than lap-cool would. The long averaging window matters as much as
        # the low duty here — audible ramping up and down draws more attention than
        # a steady speed does, so smooth the response rather than tracking every
        # spike. Above 72 °C it ramps hard, because by then quiet has lost.
        quiet = {
          fanSpeedUpdateFrequency = 5;
          movingAverageInterval = 40;
          speedCurve = [
            {
              temp = 0;
              speed = 0;
            }
            {
              temp = 50;
              speed = 0;
            }
            {
              temp = 65;
              speed = 15;
            }
            {
              temp = 72;
              speed = 30;
            }
            {
              temp = 80;
              speed = 55;
            }
            {
              temp = 85;
              speed = 75;
            }
            {
              temp = 90;
              speed = 100;
            }
          ];
        };
      };
    };
  };

  # The fw-fanctrl CLI reads /etc/fw-fanctrl/config.json when no --config is
  # given (DEFAULT_CONFIGURATION_FILE_PATH), but the nixpkgs module only hands
  # its generated file to the daemon via --config and never populates /etc, so
  # every ad-hoc `fw-fanctrl` invocation fails on the missing path.
  #
  # The module builds that file in a `let` inside its `config` block, so there is
  # no option to reference — the merge below has to mirror hardware/fw-fanctrl.nix
  # by hand (the keepDefaultStrategies = true branch). Keeping the derivation
  # names ("user.json", "config.json") and the jq invocation identical to the
  # module's makes the two evaluate to the same store path, so this symlink
  # resolves to the exact file the running daemon has open rather than a copy
  # that could drift.
  environment.etc."fw-fanctrl/config.json".source =
    let
      cfg = config.hardware.fw-fanctrl;
      userConfig = (pkgs.formats.json { }).generate "user.json" cfg.settings;
    in
    pkgs.runCommand "config.json" { } ''
      ${lib.getExe pkgs.jq} -s '.[0] * .[1]' ${cfg.package}/share/fw-fanctrl/config.json ${userConfig} >$out
    '';

  virtualisation = {
    docker = {
      enable = true;
      autoPrune = {
        enable = true;
        dates = "weekly";
        flags = [
          "--all"
          "--filter=until=336h"
        ];
      };
    };

    libvirtd = {
      enable = true;
      qemu.swtpm.enable = true;
    };
    spiceUSBRedirection.enable = true;
  };
}
