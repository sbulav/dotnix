{
  config,
  lib,
  namespace,
  ...
}:
with lib;
with lib.custom;
let
  householdDnsSettings = lib.custom.dns.resolvedSettings;
  cfg = config.${namespace}.containers.homepage;
  ctr = config.${namespace}.containers;
  # A dashboard entry exists only while its service's container is enabled;
  # mkIf can't do this, the services option leaves a disabled one as {}.
  entry =
    svc: name: value:
    optional ctr.${svc}.enable { ${name} = value; };
  # Drop a group whose entries are all disabled instead of rendering it empty.
  group = name: entries: optional (entries != [ ]) { ${name} = entries; };
in
{
  options.${namespace}.containers.homepage = with types; {
    enable = mkBoolOpt false "Enable homepage nixos-container;";
    host = mkOpt str "homepage.sbulav.ru" "The host to serve homepage on";
    hostAddress = mkOpt str "172.16.64.10" "With private network, which address to use on Host";
    localAddress = mkOpt str "172.16.64.101" "With privateNetwork, which address to use in container";
    secret_file = mkOpt str "secrets/zanoza/default.yaml" "SOPS secret to get creds from";
  };

  imports = [
    (import ../shared/shared-adguard-dns-rewrite.nix {
      host = "${cfg.host}";
      rewrite_enabled = cfg.enable;
    })
  ];
  config = mkIf cfg.enable {
    custom.containers.traefik.routes = {
      homepage = {
        host = "${cfg.host}";
        url = "http://${cfg.localAddress}:8082";
      };
      "allowedips-homepage" = {
        service = "homepage";
        host = "${cfg.host}";
        url = "http://${cfg.localAddress}:8082";
        middlewares = [
          "secure-headers"
          "allow-lan"
        ];
        clientIPs = [
          "172.16.64.0/24"
          "192.168.80.0/20"
        ];
      };
    };

    custom.security.sops.secrets = {
      # Environment file using template
      "homepage-env" = lib.custom.secrets.containers.envFileWithRestart "homepage" // {
        sopsFile = lib.snowfall.fs.get-file "${cfg.secret_file}";
      };
    };
    containers.homepage = {
      ephemeral = true;
      autoStart = true;

      privateNetwork = true;
      # Need to add 172.16.64.0/18 on router
      hostAddress = "${cfg.hostAddress}";
      localAddress = "${cfg.localAddress}";

      bindMounts = {
        "${config.sops.secrets."homepage-env".path}" = {
          isReadOnly = true;
        };
      };

      config = _: {
        services.homepage-dashboard = {
          environmentFiles = [ config.sops.secrets.homepage-env.path ];
          enable = true;
          settings = {
            title = "Homelab";
            # theme = "dark";
            fullWidth = true;
            headerStyle = "clean";
            layout = [
              { Media = { }; }
              { Downloads = { }; }
              { Automation = { }; }
              {
                Network = {
                  style = "row";
                  columns = 3;
                };
              }
              {
                Infrastructure = {
                  style = "row";
                  columns = 3;
                };
              }
              {
                Tools = {
                  style = "row";
                  columns = 3;
                };
              }
            ];
          };
          customCSS = ''
            #inner_wrapper {
              --canvas: #191821;
              --panel: #23222d;
              --line: #3a3748;
              --ink: #f0edf8;
              --muted: #b4afc5;
              --accent: #c5b5f4;
              background: var(--canvas);
              color: var(--ink);
              font-family: Inter, system-ui, sans-serif;
            }

            #inner_wrapper > div {
              max-width: 82rem;
              padding-inline: clamp(1rem, 3vw, 2.5rem);
            }

            #information-widgets {
              margin: 0 0 1.35rem;
              padding: 1.5rem 0 1rem;
              border-bottom: 1px solid var(--line);
            }

            #widgets-wrap {
              align-items: center;
              row-gap: .75rem;
            }

            #widgets-wrap > :empty {
              display: none;
            }

            .information-widget-greeting span {
              color: var(--ink);
              font-weight: 700;
              letter-spacing: -.045em;
            }

            /* Homepage 1.12 uses flex lists for columns and grid lists for rows. */
            #layout-groups {
              display: grid;
              grid-template-columns: minmax(0, 1fr);
              gap: 1.25rem;
              margin: 0;
            }

            #layout-groups > .services-group {
              min-width: 0;
              padding: 0;
            }

            .service-group-name {
              color: var(--accent);
              font-size: .875rem;
              font-weight: 650;
            }

            #layout-groups .services-list {
              gap: .45rem;
              margin-top: .45rem;
            }

            #layout-groups .services-list.grid {
              grid-template-columns: repeat(3, minmax(0, 1fr));
            }

            .service-card {
              margin: 0;
              padding: 0;
              border: 1px solid var(--line);
              border-radius: .45rem;
              background: var(--panel);
              box-shadow: none;
              color: var(--ink);
            }

            .service-card:hover,
            .service-card:focus-within {
              border-color: var(--accent);
              background: color-mix(in srgb, var(--panel), var(--accent) 8%);
              color: var(--ink);
            }

            .service-title {
              align-items: center;
            }

            .service-icon {
              width: 2.75rem;
              padding-left: .35rem;
            }

            .service-icon img,
            .service-icon svg {
              width: 1.4rem;
              height: 1.4rem;
            }

            .service-name {
              padding: .625rem .4rem;
              font-weight: 600;
            }

            .service-container {
              padding: 0 .45rem .5rem;
            }

            .service-block {
              margin: 0;
              padding: .2rem .15rem;
              background: transparent;
            }

            .service-block + .service-block {
              border-left: 1px solid var(--line);
            }

            .service-block > :first-child {
              font-size: .8125rem;
              font-weight: 600;
              font-variant-numeric: tabular-nums;
            }

            .service-block > :last-child {
              color: var(--muted);
              font-size: .6875rem;
              font-weight: 500;
              text-transform: none;
            }

            #layout-groups .services-group:has(.service[id^="tool-"]) .services-list {
              max-width: 34rem;
            }

            #layout-groups :is(a, button):focus-visible {
              outline: 2px solid var(--accent);
              outline-offset: -2px;
            }

            @media (min-width: 64rem) {
              #layout-groups {
                grid-template-columns: repeat(6, minmax(0, 1fr));
              }

              #layout-groups > .services-group {
                grid-column: span 2;
              }

              #layout-groups > .services-group:has(.services-list.grid) {
                grid-column: span 3;
              }

              #layout-groups > .services-group:has(.service[id^="tool-"]) {
                grid-column: 1 / -1;
              }
            }

            @media (min-width: 46rem) and (max-width: 63.999rem) {
              #layout-groups .services-list.flex {
                display: grid;
                grid-template-columns: repeat(3, minmax(0, 1fr));
              }
            }

            @media (max-width: 45.999rem) {
              #information-widgets {
                padding: 1rem 0 .75rem;
              }

              #widgets-wrap > .widget-container:has(.information-widget-resource) {
                width: 100%;
              }

              .information-widget-resource {
                flex: 1 1 0;
                min-width: 0;
                margin-right: .5rem;
              }

              .information-widget-resource > div {
                flex: 1;
                min-width: 0;
                margin-left: .35rem;
              }

              .information-widget-resource > div > div:first-child {
                gap: .25rem;
                font-size: .6875rem;
                white-space: nowrap;
              }

              .information-widget-resource svg {
                width: 1rem;
                height: 1rem;
                flex-shrink: 0;
              }

              #layout-groups .services-list.grid {
                grid-template-columns: repeat(2, minmax(0, 1fr));
              }
            }

            @media (min-width: 23rem) and (max-width: 45.999rem) {
              #layout-groups .services-group:has(.service[id^="tool-"]) .services-list {
                grid-template-columns: repeat(3, minmax(0, 1fr));
              }

              .service[id^="tool-"] .service-icon {
                width: 1.85rem;
              }

              .service[id^="tool-"] .service-name {
                font-size: .75rem;
              }
            }

            @media (prefers-reduced-motion: reduce) {
              #layout-groups * {
                animation: none !important;
                transition: none !important;
              }
            }
          '';
          widgets = [
            {
              greeting = {
                text = "Homelab";
                text_size = "3xl";
              };
            }
            {
              resources = {
                cpu = true;
                cputemp = true;
                memory = true;
              };
            }
          ];
          services =
            group "Network" (
              entry "traefik" "Traefik" {
                icon = "traefik";
                href = "https://traefik.${ctr.traefik.domain}";
                widget = {
                  type = "traefik";
                  url = "https://traefik.${ctr.traefik.domain}";
                  fields = [
                    "routers"
                    "services"
                  ];
                };
              }
              ++ entry "adguard" "AdGuard Home" {
                icon = "adguard-home";
                href = "https://${ctr.adguard.host}";
                widget = {
                  type = "adguard";
                  url = "http://${ctr.adguard.localAddress}:3000";
                  fields = [
                    "queries"
                    "blocked"
                  ];
                };
              }
              ++ entry "sing-box" "sing-box (zanoza)" {
                icon = "mdi-lan-connect";
                href = "https://${ctr.sing-box.host}";
              }
            )
            ++ group "Media" (
              entry "jellyfin" "Jellyfin" {
                icon = "jellyfin";
                href = "https://${ctr.jellyfin.host}";
                widget = {
                  type = "jellyfin";
                  key = "{{HOMEPAGE_VAR_JELLYFIN_API_KEY}}";
                  url = "http://${ctr.jellyfin.localAddress}:8096";
                  # Jellyfin 12 dropped the /emby route prefix and the api_key
                  # query / X-Emby-Token auth; version 2 calls the bare routes
                  # with an "Authorization: MediaBrowser Token=" header.
                  version = 2;
                  fields = [
                    "movies"
                    "series"
                  ];
                  enableBlocks = true; # optional, defaults to false
                  enableNowPlaying = true; # optional, defaults to true
                  enableUser = true; # optional, defaults to false
                  showEpisodeNumber = true; # optional, defaults to false
                  expandOneStreamToTwoRows = false; # optional, defaults to true
                };
              }
              ++ entry "immich" "Immich" {
                icon = "immich";
                href = "https://${ctr.immich.host}";
                widget = {
                  type = "immich";
                  version = 2;
                  key = "{{HOMEPAGE_VAR_IMMICH_API_KEY}}";
                  url = "http://${ctr.immich.localAddress}:2283";
                  fields = [
                    "photos"
                    "videos"
                    "storage"
                  ];
                };
              }
              ++ entry "opencloud" "OpenCloud" {
                icon = "mdi-cloud-outline";
                href = "https://${ctr.opencloud.host}";
                siteMonitor = "http://${ctr.opencloud.localAddress}:9200/healthz";
              }
            )
            ++ group "Downloads" (
              entry "qbittorrent" "qBittorrent" {
                icon = "qbittorrent";
                href = "https://${ctr.qbittorrent.host}";
                widget = {
                  type = "qbittorrent";
                  url = "http://${ctr.qbittorrent.localAddress}:${toString ctr.qbittorrent.webuiPort}";
                };
              }
              ++ entry "flood" "Flood" {
                icon = "flood";
                href = "https://${ctr.flood.host}";
                widget = {
                  type = "flood";
                  url = "http://${ctr.flood.localAddress}:3000";
                };
              }
            )
            ++ group "Automation" (
              entry "sonarr" "Sonarr" {
                icon = "sonarr";
                href = "https://${ctr.sonarr.host}";
                widget = {
                  type = "sonarr";
                  url = "http://${ctr.sonarr.localAddress}:8989";
                  key = "{{HOMEPAGE_VAR_SONARR_API_KEY}}";
                };
              }
              ++ entry "radarr" "Radarr" {
                icon = "radarr";
                href = "https://${ctr.radarr.host}";
                widget = {
                  type = "radarr";
                  url = "http://${ctr.radarr.localAddress}:7878";
                  key = "{{HOMEPAGE_VAR_RADARR_API_KEY}}";
                  fields = [
                    "wanted"
                    "queued"
                    "movies"
                  ];
                };
              }
              ++ entry "prowlarr" "Prowlarr" {
                icon = "prowlarr";
                href = "https://${ctr.prowlarr.host}";
                widget = {
                  type = "prowlarr";
                  url = "http://${ctr.prowlarr.localAddress}:9696";
                  key = "{{HOMEPAGE_VAR_PROWLARR_API_KEY}}";
                  fields = [
                    "numberOfGrabs"
                    "numberOfQueries"
                    "numberOfFailQueries"
                  ];
                };
              }
            )
            ++ group "Tools" (
              entry "herdr-remote" "Herdr" {
                id = "tool-herdr";
                icon = "mdi-console";
                href = "https://${ctr.herdr-remote.host}";
              }
              ++ entry "gymup-report" "GymUp" {
                id = "tool-gymup";
                icon = "mdi-dumbbell";
                href = "https://${ctr.gymup-report.host}";
              }
              ++ entry "gstrummer" "GStrummer" {
                id = "tool-gstrummer";
                icon = "mdi-guitar-electric";
                href = "https://${ctr.gstrummer.host}";
              }
            );
        };

        networking = {
          firewall = {
            enable = true;
            allowedTCPPorts = [ 8082 ];
          };
          useHostResolvConf = false;
        };

        services.resolved = {
          enable = true;
          settings.Resolve = householdDnsSettings;
        };
        system.stateVersion = "24.11";
      };
    };
  };
}
