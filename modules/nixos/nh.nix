{ config, lib, ... }:
let
  cfg = config.nixos_modules.nh;

  enable = lib.mkEnableOption "nh";
  settings = lib.mkOption {
    type = lib.types.submodule {
      options = {
        inherit flake clean;
      };
    };
    description = "nh settings";
  };

  flake = lib.mkOption {
    type = lib.types.str;
    description = "Location of system/home-manager configuration";
  };
  clean = lib.mkOption {
    type = lib.types.bool;
    description = "Should a systemd timer prune old generations and gcroots";
    default = true;
  };

  keepGenerations = 3;
in
{
  options.nixos_modules.nh = {
    inherit enable settings;
  };

  config = lib.mkIf cfg.enable {
    boot.loader.systemd-boot.configurationLimit = lib.mkIf cfg.settings.clean keepGenerations;

    # Runs at each switch, after the new generation is linked, so the count is
    # bounded without waiting for the weekly clean; the store is freed by it.
    system.activationScripts.pruneSystemGenerations = lib.mkIf cfg.settings.clean ''
      ${config.nix.package}/bin/nix-env -p /nix/var/nix/profiles/system --delete-generations +${toString keepGenerations}
    '';

    programs.nh = {
      enable = true;
      clean = lib.mkIf cfg.settings.clean {
        enable = true;
        # nix-direnv roots each project's devShell via gcroots/auto and already
        # replaces the old one on rebuild; letting nh clean gcroots would drop
        # idle projects' devShells and force a full re-download on next `cd`.
        extraArgs = "--keep ${toString keepGenerations} --no-gcroots";
      };
      flake = cfg.settings.flake;
    };
  };
}
