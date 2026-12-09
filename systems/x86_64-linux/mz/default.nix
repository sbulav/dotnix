{
  pkgs,
  lib,
  inputs,
  ...
}:
let
  wallpapers = inputs.wallpapers-nix.packages.${pkgs.stdenv.hostPlatform.system}.full;
  homeLabSplitDnsScript = pkgs.writeShellScript "home-lab-split-dns" ''
    set -eu

    apply_iface() {
      iface="$1"

      if [ -z "$iface" ]; then
        return 0
      fi

      addresses="$(${pkgs.iproute2}/bin/ip -o -4 addr show dev "$iface" 2>/dev/null || true)"

      case "$addresses" in
        *" inet 192.168.8"[0-9].*|*" inet 192.168.9"[0-5].*)
          ${pkgs.systemd}/bin/resolvectl dns "$iface" ${lib.concatStringsSep " " lib.custom.dns.resolvers} || true
          ${pkgs.systemd}/bin/resolvectl domain "$iface" '~sbulav.ru' sbulav.ru || true
          ${pkgs.systemd}/bin/resolvectl default-route "$iface" no || true
          ${pkgs.systemd}/bin/resolvectl flush-caches || true
          ;;
      esac
    }

    if ! ${pkgs.systemd}/bin/resolvectl status >/dev/null 2>&1; then
      exit 0
    fi

    if [ "$#" -gt 0 ]; then
      iface="$1"
      event="''${2:-}"

      case "$event" in
        up|dhcp4-change|connectivity-change) ;;
        *) exit 0 ;;
      esac

      apply_iface "$iface"
      exit 0
    fi

    while IFS= read -r line; do
      set -- $line
      apply_iface "''${2%:}"
    done < <(${pkgs.iproute2}/bin/ip -o -4 addr show)
  '';
in
{
  imports = [ ./hardware-configuration.nix ];
  system = {
    wallpaper = "${wallpapers}/share/wallpapers/unorganized/vu_meter_code_neon.png";
    # Enable Bootloader
    boot.efi.enable = true;
    boot.efi.quiet = true;
    battery.enable = false; # Only for laptops, they will still work without it, just improves battery life
    sleep = {
      enable = true;
      gvfsUnmountFix.enable = true;
      audioResumeFix.enable = true;
    };

    nix.cache-servers = [
      {
        url = "http://beez.sbulav.ru:5000";
        key = "beez.sbulav.ru:g3AGSm7ZgXhEvJCO/z7TPsykfj/F+aHGO4h7QcUGTD8=";
        priority = 10;
      }
      # Official noctalia cache (issue #37 shell trial) — the flake input pins
      # the upstream `cachix` branch, so builds should always hit this.
      {
        url = "https://noctalia.cachix.org";
        key = "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4=";
        priority = 12;
      }
    ];
  };
  hardware = {
    bluetooth.enable = true;
    bluetoothmy = {
      enable = true;
      # Sony 1000X: multipoint, but on power-on it pages only the phone.
      autoConnect = [ "58:18:62:86:41:56" ];
      musicOnly = true;
      # GB205 HDMI (monitor speakers), not the AKG mic's headphone out.
      fallbackSink = "alsa_output.pci-0000_01_00.1.hdmi-stereo";
    };
    cpu.amd.enable = true;
    fingerprint.enable = false;
    gpu.intel.enable = false;
    gpu.nvidia.enable = true;
    openglmy.enable = true;
    rgb.openrgb.enable = true;
    yubikey = {
      enable = true;
      smartcard.enable = true;
    };
    scanning.enable = false;
    # MSI MAG X870E Tomahawk fan headers + Lian Li Galahad II LCD AIO
    sensors = {
      enable = true;
      nct6687d = true;
      liquidctl = true;
    };
    # XBOX Wireless controller
    xone.enable = true;
    xpadneo.enable = false;
  };

  # The spare ADATA LEGEND 900 (sn 2P322L1547KC, slot M2_1) hangs on the way
  # out of APST PS4 (4 mW, 30 ms exit latency) and falls off the bus
  # ("CSTS=0xffffffff ... D3cold to D0"), on 14 of 18 boots. The default limit
  # of 100000 us allows PS4; 15000 excludes it and keeps PS3 (25 mW, 5 ms).
  # Idle→wake testing dropped at cycle 203 with PS4 allowed and passed 1000/1000
  # cycles without it. Applies to both NVMe drives, which costs about 20 mW.
  # Once dropped, only a full power-off (not a warm reboot) brings the drive back.
  boot.kernelParams = [ "nvme_core.default_ps_max_latency_us=15000" ];

  # snd-usb-audio sets a sample rate on every altsetting while probing, and
  # both USB audio devices are slow to accept one: the AKG C44 takes ~414 ms
  # for each of its 10, and the MSI onboard card takes 35-150 ms for each of 74.
  # That held systemd-modules-load (and nvidia behind it) for ~10 s at boot.
  # skip_iface_setup skips the probe-time setup; the rate is set anyway when a
  # stream opens. Measured on 6.18.66: AKG 4.8 s -> 0.35 s, MSI 5.2 s -> 0.98 s.
  boot.extraModprobeConfig = ''
    options snd-usb-audio quirk_flags=0ecb:1f58:skip_iface_setup;0db0:cd0e:skip_iface_setup
  '';

  # Omarchy 4.6 reclaim policy for 64 GiB desktops: a small, fast zram
  # (min(RAM/2, 8 GiB), lzo-rle) and swappiness 1, so clean page cache goes
  # before live desktop pages. A full-RAM zstd zram can pin over half of
  # memory in compressed pools and stall in direct reclaim.
  zramSwap = {
    algorithm = "lzo-rle";
    memoryPercent = 50;
    memoryMax = 8 * 1024 * 1024 * 1024;
  };
  boot.kernel.sysctl = {
    "vm.swappiness" = 1;
    "vm.vfs_cache_pressure" = 100;
  };
  # With only 8 GiB of zram, a fast burst in a browser or build can fill it
  # before oomd reacts. Cap app-graphical.slice at MemTotal (63843 MiB) minus
  # 11 GiB (8 GiB zram + ~3 GiB for session, system and kernel), so the burst
  # hits a cgroup OOM instead (Omarchy omarchy-apply-high-memory).
  systemd.user.slices.app-graphical.sliceConfig.MemoryMax = "52579M";

  # Activate home-manager at login instead of in a boot oneshot that held
  # systemd-user-sessions (and so greetd) back by 3.6 s.
  home-manager.startAsUserService = true;

  # The same spare drive. nofail plus a short device timeout means a hung or
  # missing drive never blocks boot (it skips the mount instead of waiting 90 s).
  # Keep only expendable data here until it has a week of drop-free boots.
  fileSystems."/mnt/data" = {
    device = "/dev/disk/by-uuid/b5e861fa-3a76-4c74-8491-04b19f582660";
    fsType = "ext4";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=10s"
    ];
  };

  environment.systemPackages = with pkgs; [
    # herdr-relay browses this host's project roots by running a python3
    # helper over non-interactive SSH; without python3 on the system PATH
    # every browse of this host fails as "Folder is unavailable".
    python3
  ];

  # Direct KMS capture needs the capability-wrapped gsr-kms-server supplied
  # by NixOS. Without it gpu-screen-recorder falls back to pkexec and asks for
  # the root password every time a recording starts.
  programs.gpu-screen-recorder.enable = true;

  # Vendor-installed, self-updating generic binaries (Antigravity's
  # /usr/local/bin/agy) need a real /lib64 loader instead of the stub-ld.
  programs.nix-ld.enable = true;

  # Suites managed by nix, see suites by home-manager in homes
  suites = {
    common.enable = true; # Enables the basics, like audio, networking, ssh, etc.
    desktop.enable = true;
    develop.enable = true;
    games.enable = true;
  };
  custom = {
    virtualisation = {
      virt-manager.enable = false;
      kvm.enable = false;
      podman.enable = false;
    };

    # Enable for printing, configure on http://localhost:631/printers/Pantum_M6550NW_series
    services.avahi.enable = true;
    services.printing.enable = true;

    services.prometheus-exporters = {
      enable = true;
      node = {
        enable = true;
        port = 9100;
        openFirewall = true;
      };
      smartctl = {
        enable = true;
        port = 9633;
        openFirewall = true;
        devices = [
          "/dev/nvme0n1"
          "/dev/nvme1n1"
        ];
      };
    };
  };
  # Split DNS for the home lab: force *.sbulav.ru to the home AdGuard
  # (172.16.64.104) whenever we are on the home LAN, even when a corporate
  # VPN injects its own DNS servers. Otherwise sbulav.ru resolves to the
  # router's public IP instead of the LAN address behind it.
  networking.search = lib.mkForce [ ];

  networking.networkmanager = {
    dns = "systemd-resolved";
    dispatcherScripts = [
      {
        source = homeLabSplitDnsScript;
        type = "basic";
      }
    ];
  };

  services.resolved = {
    enable = true;
    # Stationary home-LAN desktop: all lookups go to the household AdGuard pair
    # (zanoza + beez), whose parallel encrypted upstreams dodge public DNS faults
    # (Cloudflare SERVFAILs nalog.ru, Google drops this uplink) and keep the
    # router's googlevideo.com routing. No public fallback: one blip pins resolved to it.
    settings.Resolve = lib.custom.dns.resolvedSettings // {
      DNSSEC = "false";
    };
  };

  systemd.services = {
    home-lab-split-dns = {
      description = "Apply split DNS for home lab domains";
      after = [
        "NetworkManager.service"
        "systemd-resolved.service"
      ];
      wants = [
        "NetworkManager.service"
        "systemd-resolved.service"
      ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${homeLabSplitDnsScript}";
      };
    };

    systemd-resolved.postStart = "${homeLabSplitDnsScript}";
  };

  # Disable gnome keyring own agents, as we use SSH via GPG-agent
  systemd.user.sockets."gcr-ssh-agent".enable = false;
  systemd.user.services."gcr-ssh-agent".enable = false;
  # Allow control of lian li galahad II
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="0416", ATTR{idProduct}=="7395", MODE="0666", GROUP="users"
  '';

  # The noctalia lockscreen authenticates against the `login` PAM stack,
  # which NixOS ships with nullok on pam_unix. sab's password is imperative
  # state (mutableUsers), so if it were ever cleared a bare Enter would
  # unlock the screen with no YubiKey. The old swaylock stack had no nullok;
  # keep that property. TTY logins with a set password are unaffected.
  # (mkForce: nixpkgs' pam module sets true for login unconditionally.)
  security.pam.services.login.allowNullPassword = lib.mkForce false;

  # Authorize zanoza's herdr-relay key so the relay can poll herdr on mz over
  # SSH non-interactively (BatchMode, no agent → uses zanoza:~/.ssh/id_ed25519).
  users.users.sab.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPhz1eq3urXjH/zUC4xdcwurGlpVml0fcisxJwx25aRE sab@zanoza"
  ];

  # ======================== DO NOT CHANGE THIS ========================
  system.stateVersion = "25.11";
  # ======================== DO NOT CHANGE THIS ========================
}
