{
  lib,
  inputs,
  pkgs,
  ...
}:
with lib.custom;
let
  wallpapers = inputs.wallpapers-nix.packages.${pkgs.stdenv.hostPlatform.system}.full;
in
{
  custom = {
    user = {
      enable = true;
    };

    ai.usage = enabled;

    desktop = {
      hyprland = {
        enable = true;
        # Auto-detect monitors initially - update with actual port names after NVIDIA drivers load
        # Run 'hyprctl monitors' to see actual port names (e.g., DP-1, DP-2, HDMI-A-1)
        # Previous Intel Arc config: HDMI-A-1,1920x1080,0x0,1 and DP-2,3840x2560@60,1920x0,2
        monitors = [
          # ",preferred,auto,auto"
          "HDMI-A-1,1920x1200@60,0x0,1"
          "DP-1,3840x2560@60,1920x0,2"
          ",preferred,auto,auto"
        ];
        # Keep the nine bound workspaces alive while empty: noctalia's
        # taskbar only draws a workspace Hyprland still reports, and the
        # waybar look this replaces showed all of them at once.
        workspaces.persistent = true;
        workspaces.monitorBindings = {
          "1" = "DP-1";
          "2" = "DP-1";
          "3" = "DP-1";
          "4" = "DP-1";
          "5" = "DP-1";
          "6" = "DP-1";
          "7" = "HDMI-A-1";
          "8" = "HDMI-A-1";
          "9" = "HDMI-A-1";
        };
        windowPolish.enable = true;
        keybindings = {
          copy = "C";
          paste = "V";
          clipboard = "SHIFT C";
          extra = [
            # ALT+Print is now region->annotate (screenshot addon).
            # Move record-screen toggle to SUPER+ALT+Print.
            ''hl.bind("SUPER + ALT + Print", hl.dsp.exec_cmd("/run/current-system/sw/bin/uwsm-app -- record-screen toggle"), { description = "Toggle smart screen recording" })''
            ''hl.bind("SUPER + XF86AudioMute", hl.dsp.exec_cmd("/run/current-system/sw/bin/uwsm-app -- audio-output-cycle"), { description = "Cycle audio output" })''
          ];
        };
      };
      addons = {
        system-polish = {
          enable = true;
          audioOutputCycle.enable = true;
        };
        # Noctalia shell (issue #37): bar, notifications, OSD, launcher,
        # session menu, wallpaper engine, lock, idle, sysmon widgets and the
        # mic VU meter plugin. The old waybar/mako/rofi/wlogout/hyprpaper/
        # waypaper/swaylock/hypridle stack was removed from the repo after
        # the trial — rollback is now a git revert, not a re-enable.
        noctalia = {
          enable = true;
          # This host runs the wallpaper-derived palette (picked in the
          # settings GUI, which owns [theme]), so bar accents come from the
          # M3 roles rather than vu-neon literals — literal neons over a
          # wallpaper palette clash. Flip to "theme" together with the GUI.
          colorSource = "wallpaper";
          # Same picker directory waypaper used, behind a stable symlink;
          # the default wallpaper still flows through the shared
          # addons.wallpaper option below.
          pickerDirectory = "${wallpapers}/share/wallpapers";
          # Port of the old waybar akg-vu-meter (default sourceMatch AKG_C44).
          micVuMeter.enable = true;
        };
        # Pump LCD + RGB follow the noctalia palette (udev rule for
        # 0416:7395 lives in the mz system config).
        galahad-lcd = enabled;
        quake-console = {
          enable = true;
          sessionName = "default";
        };
        woomer = enabled;
        kitty = disabled;
        wezterm = {
          enable = true;
          # Native Wayland deadlocks after noctalia powers all outputs off.
          # XWayland survives the same DPMS cycle; use a larger font to
          # compensate for X11's 96 DPI on the 2x DP-1 output.
          forceXWayland = true;
          fontSize = 24;
        };
        "wlr-which-key" = disabled;
        screenshot = {
          enable = true;
          smart.enable = true;
          ocr = {
            enable = true;
            languages = "eng+rus";
          };
        };
        wallpaper = "${wallpapers}/share/wallpapers/unorganized/vu_meter_code_neon.png";
      };
    };

    ai = {
      antigravity = enabled;
      opencode = enabled;
      claude = enabled;
      codex = enabled;
      mcp-k8s-go = enabled;
    };

    apps = {
      voxtype = {
        enable = true;
        # Whisper over Parakeet: Parakeet v3 language-detects per utterance
        # and has no constraint option, so short English clips get
        # transliterated into Russian ("can you hear me" -> "Каню Хирми").
        # Whisper's constrained auto-detect pins detection to en/ru, and
        # large-v3-turbo on the 5070 (Vulkan) is roughly Parakeet speed.
        engine = "whisper";
        language = [
          "en"
          "ru"
        ];
        # Same chord the old whisper-dictation evdev daemon used.
        pushToTalkBind = "ALT + slash";
        toggleBind = "SUPER + CONTROL + X";
        # Noctalia's mic meter shows recording and transcription progress.
        settings = {
          osd.enabled = false;
          output.notification.on_transcription = false;
        };
        # Direct wtype text synthesis breaks with Colemak/Cyrillic and drops
        # characters in Electron. Paste mode transfers the text atomically;
        # its Ctrl-Shift-V chord uses CLIPBOARD in both WezTerm and Obsidian.
        outputMode = "paste";
      };
      obsidian = {
        enable = true;
        syncEngine = enabled;
      };
      ktalk = enabled;
      mpv = enabled;
      libreoffice = enabled;
      thunderbird = enabled;
    };

    cli-apps = {
      argocd = enabled;
      atuin = enabled;
      bottom = enabled;
      fastfetch = enabled;
      herdr = enabled;
      home-manager = enabled;
      yazi = enabled;
    };
    tools = {
      direnv = disabled;
      gh = enabled;
      git = {
        enable = true;
        enableSigning = true;
        gpgProgram = "${pkgs.custom.gpg-smart-sign}/bin/gpg-smart-sign";
        signingKey = "15DB4B4A58D027CB73D0E911D06334BAEC6DC034"; # YubiKey key (fallback: 7C43420F61CEC7FB)
      };
      k9s = enabled;
      opentofu = disabled;
      fj = enabled;
      fj-ex = enabled;
      disktree = enabled;
      record-screen = enabled;
      sqlite-jira = enabled;
      yandex-cloud = disabled;
    };
    security = {
      gpg = {
        enable = true;
        agentTimeout = 5;
        yubikeyKeyId = ""; # Auto-detect from YubiKey card
        fallbackKeyId = "7C43420F61CEC7FB";
      };
      vault = enabled;
      openconnect = {
        enable = true;
        routes.lanGateway = "192.168.89.1";
      };
      sops = {
        enable = true;
        # Shared module auto-resolves to secrets/sab/default.yaml
        commonSecrets.enableCredentials = true;
        profile = "home";
      };
    };
  };

  # env_credentials now handled by commonSecrets.enableCredentials = true
  home.stateVersion = "25.11";
}
