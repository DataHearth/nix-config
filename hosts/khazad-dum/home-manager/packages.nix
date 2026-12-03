{
  pkgs,
  config,
  ...
}:
{
  home.packages = with pkgs; [
    ccusage
    flacora
    dust
    fd
    gh
    hyperfine
    jq
    libnotify
    ripgrep
    sd
    unzip
    wget
    xh
    zip
    playerctl
    brightnessctl
    wl-clipboard
    sops
    attic-client
    docker-compose
    docker-buildx

    nerd-fonts.jetbrains-mono
    nerd-fonts.mononoki
    nerd-fonts.fira-code
    noto-fonts-cjk-serif # support for chinese/japanese characters
    noto-fonts-cjk-sans # support for chinese/japanese characters

    gnome-calculator
    # signal-desktop deprecated its `commandLineArgs` override argument in
    # favour of a wrapper. Its desktop entry execs `signal-desktop` by name, so
    # shadowing the binary on PATH covers launcher starts too.
    (symlinkJoin {
      name = "signal-desktop-wrapped";
      paths = [ signal-desktop ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = ''
        wrapProgram $out/bin/signal-desktop \
          --add-flags --password-store=gnome-libsecret \
          --add-flags --use-tray-icon
      '';
      inherit (signal-desktop) meta;
    })
    (
      # Discord 1.0.171 dropped the legacy module updater, so the modules nixpkgs
      # stages under ~/.config/discord/<ver>/modules are never loaded ("Cannot find
      # module 'discord_desktop_core'"). Backport of NixOS/nixpkgs#596428; the
      # assert fails once that lands in nixos-unstable, then delete this block.
      let
        d = discord.override { commandLineArgs = "--ozone-platform=wayland"; };
      in
      d.override {
        unwrappedDiscord = d.unwrappedDiscord.overrideAttrs (
          old:
          assert !lib.hasInfix "localModulesRoot" (old.postInstall or "");
          {
            nativeBuildInputs = old.nativeBuildInputs ++ [ jq ];
            postInstall = (old.postInstall or "") + ''
              for app in $out/opt/*/; do
                jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
                  "$app/resources/build_info.json" > build_info.json
                install -m444 build_info.json "$app/resources/build_info.json"
              done
            '';
          }
        );
      }
    )
    vlc
    rquickshare
    proton-authenticator
    audacity
    spotify
    bruno
    claude-desktop
    opencloud-desktop
    obsidian
  ];

  programs = {
    btop.enable = true;
    eza.enable = true;
    fzf = {
      enable = true;
      # Atuin owns Ctrl-R (history search); yield fzf's competing binding to it
      # while keeping fzf's Ctrl-T / Alt-C widgets. "" is the module's supported
      # way to disable the Ctrl-R widget.
      historyWidget.command = "";
    };
    gpg.enable = true;
    home-manager.enable = true;
    streamline-player.enable = true;
    zoxide.enable = true;
    qmd = {
      enable = true;
      package = pkgs.qmd;
    };

    nh = {
      enable = true;
      homeFlake = "${config.xdg.configHome}/nix-config";
      clean = {
        enable = true;
        dates = "monthly";
        extraArgs = "--keep 3 --keep-since 30d --optimise";
      };
    };
  };
}
