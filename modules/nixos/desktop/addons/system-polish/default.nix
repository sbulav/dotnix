{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.custom.desktop.addons.system-polish;
in
{
  options.custom.desktop.addons.system-polish = with types; {
    enable = mkBoolOpt false "Enable Omarchy-inspired desktop session and system polish.";

    clamshell.enable = mkBoolOpt false "Use dock-aware lid handling for a laptop.";
  };

  config = mkIf cfg.enable {
    systemd = {
      # UWSM places graphical applications in app.slice. Limit oomd (enabled
      # fleet-wide via system.memory) to that slice so the compositor and the
      # rest of the session stay protected.
      user.slices.app.sliceConfig = {
        ManagedOOMMemoryPressure = "kill";
        ManagedOOMMemoryPressureLimit = "60%";
        ManagedOOMSwap = "kill";
      };

      # Keep the compositor, shell, audio and portals (session.slice)
      # resident and responsive under heavy app.slice load: no swap for its
      # anonymous pages, soft reclaim protection for its code and shader
      # pages, and 5x the CPU weight of apps (Omarchy 4.6).
      user.slices.session.sliceConfig = {
        MemorySwapMax = 0;
        MemoryLow = "768M";
        CPUWeight = 500;
      };

      # Act on 10 s of sustained memory stall instead of 20 s (Omarchy 4.6).
      oomd.settings.OOM.DefaultMemoryPressureDurationSec = "10s";

      # Keep khugepaged from forcing compaction while collapsing MADV_HUGEPAGE
      # regions; THP itself stays at the kernel's madvise default.
      tmpfiles.rules = [
        "w! /sys/kernel/mm/transparent_hugepage/khugepaged/defrag - - - - 0"
      ];

      # Fast shutdown: a process ignoring SIGTERM shouldn't stall poweroff
      # for 90 s (Omarchy 4.6: 5 s system, 2 s user).
      settings.Manager.DefaultTimeoutStopSec = "5s";
      user.settings.Manager.DefaultTimeoutStopSec = "2s";

      user.services.hyprpolkitagent = {
        description = "Hyprland Polkit authentication agent";
        after = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        unitConfig.ConditionEnvironment = "WAYLAND_DISPLAY";
        serviceConfig = {
          ExecStart = "${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent";
          Restart = "on-failure";
          Slice = "session.slice";
        };
      };
    };

    services = {
      udisks2.enable = true;

      logind.settings.Login = mkIf cfg.clamshell.enable {
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "suspend";
        HandleLidSwitchDocked = "ignore";
      };
    };

    hardware = {
      i2c.enable = true;
    };

    boot.kernel.sysctl = {
      # Don't add sleep penalties to split-lock atomics (games, Wine/Proton,
      # JITs). No-op on CPUs without split-lock detection.
      "kernel.split_lock_mitigate" = 0;
      # Fold per-CPU vmstat counters every 10 s instead of every 1 s.
      "vm.stat_interval" = 10;
      # No periodic NMIs from the hard-lockup detector; the soft-lockup
      # watchdog stays on.
      "kernel.nmi_watchdog" = 0;
    };

    # Raise the Mesa shader cache cap from 1 GiB to 4 GiB.
    environment.sessionVariables.MESA_SHADER_CACHE_MAX_SIZE = "4G";

    environment.systemPackages = with pkgs; [
      ddcutil
      hyprpolkitagent
    ];

    users.users.${config.custom.user.name}.extraGroups = [ "i2c" ];
  };
}
