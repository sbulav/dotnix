# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running ‘nixos-help’).
{
  config,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
  ];

  # Bootloader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Keep the server recoverable from a full userspace/kernel lockup. The
  # motherboard exposes an AMD SP5100 TCO hardware watchdog.
  boot.kernelModules = [ "sp5100_tco" ];
  systemd.settings.Manager.RuntimeWatchdogSec = "60s";

  # The system ASint/Maxio NVMe has repeatedly timed out under I/O load.
  # Avoid its deepest autonomous power states while it is being replaced.
  #
  # The WTR Pro's ata3 link also produces ICRC/BadCRC errors with DIPM active.
  # Keep all AHCI links at maximum performance to avoid faulty LPM transitions.
  boot.kernelParams = [
    # Continuing after an oops left critical kernel threads dead and the host
    # partially hung. Reboot into a clean kernel instead.
    "oops=panic"
    "panic=30"
    "nvme_core.default_ps_max_latency_us=0"
    "ahci.mobile_lpm_policy=1"
  ];

  hardware = {
    fingerprint.enable = false;
    cpu.amd.enable = true;
    openglmy.enable = true;

    # sda-sdd are ZFS tank vdevs — ZFS schedules its own I/O, bypass bfq.
    block.scheduler."sd[a-z]" = "none";
  };

  system = {
    nix.cache-servers = [
      {
        url = "http://beez.sbulav.ru:5000";
        key = "beez.sbulav.ru:g3AGSm7ZgXhEvJCO/z7TPsykfj/F+aHGO4h7QcUGTD8=";
        priority = 10;
      }
    ];
  };

  suites = {
    server.enable = true; # Enables the basics, like neovim, ssh, etc.
    desktop.enable = false;
    develop.enable = false;
  };

  custom.security.sops = {
    enable = true;
    sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    defaultSopsFile = lib.snowfall.fs.get-file "secrets/zanoza/default.yaml";
  };

  users.users.sab.openssh.authorizedKeys.keys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDH2vxB14+ZGFFgtQ6UQ6zw33r/4e/vkMIzNKeaTnDRHmmfnjDSU5oXWt7OSCZQw8zPSbzPV7QPKC9MwEdsl9ZXr4kVxAvN/d/oI/cBU/77tMDW/m1d+SEqhztNrBfpSIavuCT+K9l1vMr/R4qoRxSfLRVsBhr3Xfk3bxZ2vh9dsefZXbL4/ebzW74RUoh1GccPqvBQJxP/+wYsyspn3lsmEi2AbIJprR6fN2Vb3pTW/D0E7k2iIcuBOd1hsw3mn5e2OpXOG2R0XcssBjlquS23up3sIujbw46gITIe1+kCLnmCfGXRDOmcUfB4ySwUlFma8RjcZg7vTGUe47PNJmo3 sab@fedoraz.sbulav.tk"
  ];

  services.nix-remote-builder.server.enable = false;

  # Keep sab's central herdr-remote relay and web app alive without a login.
  users.users.sab.linger = true;

  custom.virtualisation = {
    virt-manager.enable = false;
    kvm.enable = false;
    podman.enable = false;
  };

  custom.services = {
    ipcamCleanup.enable = true;
    ipcamJpegFix.enable = true;
    logrotate = {
      enable = true;
      # These log directories are owned by container uids that have no host user
      # names, so rotation stays as root and `su root root` (the default) is
      # what silences logrotate's parent-directory permission check.
      rules = {
        authelia.files = [ "/tank/authelia/logs/*.log" ];
        qbittorrent.files = [ "/tank/torrents/log/*.log" ];
        traefik.files = [ "/tank/traefik/logs/*.log" ];
        sing-box.files = [ "/tank/sing-box/logs/*.log" ];
      };
    };
  };

  custom.containers = {
    # {{{ Services on OS
    msmtp = {
      enable = true;
      secret_file = "secrets/zanoza/default.yaml";
    };
    restic = {
      enable = true;
      backup_host = "192.168.92.194";
      # beez ed25519 host key (ssh-keyscan -t ed25519 192.168.92.194)
      backup_host_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAjtFK9KhFpWd5YMhD+rw9T3w56gq7VnoIcag6++mH3n";
      secret_file = "secrets/zanoza/default.yaml";
      # api.telegram.org is blocked directly; deliver through sing-box.
      telegram.proxyUrl = "socks5h://172.16.64.108:20170";
    };
    ups = {
      enable = true;
    };
    nfs = {
      enable = true;
      filesystems = [
        "/tank/torrents"
        "/tank/video"
        "/tank/ipcam"
      ];
      restrictedClients = [ "192.168.80.0/20" ];
    };
    traefik = {
      enable = true;
      cf_secret_file = "secrets/zanoza/default.yaml";
      domain = "sbulav.ru";
    }; # }}}
    # {{{ Services in nixos-containers
    homepage = {
      enable = true;
      host = "home.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.101";
    };
    authelia = {
      enable = true;
      host = "authelia.sbulav.ru";
      secret_file = "secrets/zanoza/default.yaml";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.102";
    };
    adguard = {
      enable = true;
      host = "adguard.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = lib.custom.dns.resolverAddresses.zanoza;
      hostMappings = lib.custom.dns.hostMappings;
    };
    flood = {
      enable = true;
      # completed/ is a separate legacy ZFS dataset. Keep new completions on
      # tank/torrents so relocation is atomic and cannot copy partial files.
      completedDirectory = "finished";
      host = "flood.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.105";
    };
    # Route-only: proxies to herdr-remote services running locally on zanoza.
    herdr-remote = {
      enable = true;
      host = "herdr.sbulav.ru";
      relayHost = "herdr-relay.sbulav.ru";
    };
    # Route-only: static GymUp report rsynced from sab's laptop.
    gymup-report = {
      enable = true;
      host = "gym.sbulav.ru";
    };
    # Route-only: GStrummer guitar trainer, rsynced by `npm run deploy`.
    gstrummer = {
      enable = true;
      host = "guitar.sbulav.ru";
    };
    jellyfin = {
      enable = true;
      enableGPU = true;
      host = "jellyfin.sbulav.ru";
      secret_file = "secrets/zanoza/default.yaml";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.107";
      # RO view of the arr-stack library (issue #39); add the "Anime"
      # library in the Jellyfin UI pointing at /var/lib/jellyfin/media.
      arrLibraryPath = "/tank/media/library";
      libraries."TV Shows" = {
        collectionType = "tvshows";
        paths = [ "/var/lib/jellyfin/media/tv" ];
      };
      # sing-box mixed inbound (see sing-box.localAddress below); TMDB is
      # RKN-blocked and DNS-poisoned on this uplink.
      httpProxy = "http://172.16.64.108:20170";
      # IPCAM has realtime monitoring off (options.xml, set via the API);
      # pick up new recordings every 15 minutes instead.
      scheduledScan.libraries = [ "IPCAM" ];
      # The Philips TV's Android TV app is stuck on 0.18.2 (no Play Store
      # update), which can't start playback on Jellyfin 12 without this.
      legacyAuthorization = true;
    };
    # arr stack test playground (issue #39). Manual pre-steps, once:
    #   zfs create -o mountpoint=/tank/media tank/media
    #   zfs create -o mountpoint=/tank/prowlarr tank/prowlarr
    #   zfs create -o mountpoint=/tank/sonarr tank/sonarr
    #   zfs create -o mountpoint=/tank/radarr tank/radarr
    #   zfs create -o mountpoint=/tank/qbittorrent tank/qbittorrent
    # Revert: set enable = false (or drop these blocks) AND clear jellyfin's
    # arrLibraryPath (its bind mount keeps tank/media busy), rebuild, then
    # zfs destroy the five datasets above. Also remove the "Anime" and
    # "Movies" libraries in the Jellyfin UI. Nothing else in the system is
    # touched.
    prowlarr = {
      enable = true;
      enableFlareSolverr = true;
      # filmix-torznab bridge; needs the filmix-env secret in
      # secrets/zanoza/default.yaml (see the prowlarr module header).
      enableFilmix = true;
      # filmix.gg sits behind Cloudflare, unreachable direct from this
      # uplink; go through the sing-box mixed inbound.
      filmixProxy = "socks5h://172.16.64.108:20170";
      host = "prowlarr.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.113";
    };
    sonarr = {
      enable = true;
      requireRussian = true;
      preferUhd = true;
      maxReleaseSizeGB = 10;
      host = "sonarr.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.114";
    };
    radarr = {
      enable = true;
      preferUhd = true;
      # Reject releases over 10 GiB (Settings → Indexers → Maximum Size),
      # reapplied over the API on every container start.
      maxReleaseSizeGB = 10;
      host = "radarr.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.116";
    };
    qbittorrent = {
      enable = true;
      host = "qbittorrent.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.115";
    };
    sing-box = {
      enable = true;
      host = "sing-box.sbulav.ru";
      # api.telegram.org is blocked directly; deliver through sing-box
      # itself (when the refresh fails the proxy still runs on the old exits).
      notify.telegram.proxyUrl = "socks5h://172.16.64.108:20170";
      # The DE exit egresses from Hetzner (91.98.110.167), which filmix.gg's
      # Cloudflare answers with a managed challenge since 2026-12-04; FI, NL
      # and LU pass. Keeps the filmix-torznab bridge off that exit.
      cleanExit = {
        domains = [ "filmix.gg" ];
        excludeExits = [ "AliceVPN-DE-vless" ];
      };
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.108";
    };
    immich = {
      enable = true;
      host = "immich.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.109";
      secret_file = "secrets/zanoza/default.yaml";
    };
    opencloud = {
      enable = true;
      host = "opencloud.sbulav.ru";
      hostAddress = "172.16.64.10";
      localAddress = "172.16.64.110";
      secret_file = "secrets/zanoza/default.yaml";
      # Personal-space UUID for `sab` — read from
      # /tank/opencloud/posix-storage/users/<uuid>/ after first OIDC login.
      userId = "05307840-a7bf-4448-8dc4-6a9ca7375cb9";
      externalMounts = {
        Video = "/tank/video";
        # Completed data only; partial downloads remain outside OpenCloud.
        # Existing torrents keep their old paths until explicitly relocated.
        Downloads = "/tank/torrents/finished";
        LegacyDownloads = "/tank/torrents/completed";
        QBittorrent = "/tank/media/torrents/completed";
      };
    }; # }}}
  };

  # Transparent proxy gateway (YouTube unblock): the MikroTiks policy-route
  # the work TV's web traffic and home Google-service web traffic (via
  # IPIP, see homelab mikrotik/home-youtube-proxy.rsc) here; TCP 80/443 is
  # redirected via redsocks into the sing-box container's "transparent"
  # SOCKS5 inbound, where sing-box sniffs the SNI and sends only the
  # blocked YouTube names to the exit (the rest of Google, and RU, direct).
  # Scoped by sourceIps so no other work LAN host or local service is
  # affected; the routers decide which home connections arrive at all.
  custom.services.linuxTransparentProxy = {
    enable = true;
    healthCheckUrl = "https://www.youtube.com/generate_204";
    mode = "redirect";
    interface = "enp3s0";
    socksHost = "172.16.64.108";
    socksPort = 20171;
    # 12345 (module default) is taken by Grafana Alloy's HTTP listener
    listenPort = 12346;
    tcpPorts = [
      80
      443
    ];
    sourceIps = [
      "192.168.89.248" # phillips 58pus (Android TV)
      "192.168.89.1" # WorkNetZ: tv-proxy source-NATs the TV here for symmetric return (homelab mikrotik/work-proxy-symmetric-update.rsc)
      "192.168.92.0/24" # home VLAN 20 (all Wi-Fi; the defconf 192.168.90.0/24 bridge has no clients)
    ];
  };

  # These containers prepare the completed-download source directories before
  # OpenCloud binds and scans them. Never create sources on an unmounted tank.
  # qBittorrent's source directories are root:media 2775; OpenCloud needs group
  # access to write POSIX indexing xattrs without changing arr ownership.
  containers.opencloud.config = {
    users.groups.media.gid = 2000;
    users.users.opencloud.extraGroups = [ "media" ];
  };

  systemd.services."container@opencloud" = {
    after = [
      "container@flood.service"
      "container@qbittorrent.service"
    ];
    unitConfig.ConditionPathIsMountPoint = [
      "/tank/torrents"
      "/tank/media"
    ];
  };

  systemd.services.redsocks = {
    after = [ "container@sing-box.service" ];
    requires = [ "container@sing-box.service" ];
  };

  # Collection remains next to the services; storage lives independently on beez.
  custom.services.alloy = {
    enable = true;
    endpoint = "http://${lib.custom.dns.hosts.beez}:3030/loki/api/v1/push";
  };
  custom.services.prometheus-exporters = {
    enable = true;
    node.port = 3021;
    smartctl = {
      enable = true;
      devices = [
        "/dev/nvme0n1"
        "/dev/sda"
        "/dev/sdb"
        "/dev/sdc"
        "/dev/sdd"
      ];
    };
    zfsStatus.enable = true;
  };
  services.prometheus.exporters.nut = {
    enable = true;
    nutVariables = [
      "battery.charge"
      "battery.runtime"
      "battery.runtime.low"
      "battery.voltage"
      "battery.voltage.nominal"
      "input.voltage"
      "input.voltage.nominal"
      "output.voltage"
      "ups.load"
      "ups.status"
      "ups.temperature"
    ];
  };
  # Only beez's Prometheus scrapes the exporters.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -s ${lib.custom.dns.hosts.beez} -p tcp -m multiport --dports 3021,9633,9199 -j nixos-fw-accept
  '';
  networking.firewall.extraStopCommands = ''
    iptables -D nixos-fw -s ${lib.custom.dns.hosts.beez} -p tcp -m multiport --dports 3021,9633,9199 -j nixos-fw-accept || true
  '';
  # Prometheus runs on beez; its public route stays on this ingress. Grafana
  # runs on beez too but beez publishes it itself, so dashboards survive a
  # zanoza / work-site outage (grafana.sbulav.ru points at the home site).
  custom.containers.prometheus.remoteBackend = "http://${lib.custom.dns.hosts.beez}:9090";

  containers.homepage =
    let
      prometheus = config.custom.containers.prometheus;
      prometheusUrl = "https://${prometheus.host}";
      grafanaUrl = "https://grafana.sbulav.ru";
    in
    lib.mkIf config.custom.containers.homepage.enable {
      config.services.homepage-dashboard.services = lib.mkAfter [
        {
          Infrastructure = [
            {
              Grafana = {
                icon = "grafana";
                href = grafanaUrl;
                siteMonitor = "${grafanaUrl}/api/health";
              };
            }
          ]
          ++ lib.optional (prometheus.remoteBackend != null || (prometheus.enable && prometheus.publishWeb)) {
            Prometheus = {
              icon = "prometheus";
              href = prometheusUrl;
              widget = {
                type = "prometheus";
                url = prometheusUrl;
                fields = [
                  "targets_up"
                  "targets_down"
                ];
              };
            };
          }
          ++ [
            {
              "sing-box (beez)" = {
                icon = "mdi-lan-connect";
                href = "https://sing-box-beez.sbulav.ru";
              };
            }
          ];
        }
      ];
    };

  environment.systemPackages = with pkgs; [
    nixd # LSP for nix
    smartmontools
  ];
  # ======================== DO NOT CHANGE THIS ========================
  system.stateVersion = "25.11";
  # ======================== DO NOT CHANGE THIS ========================
}
