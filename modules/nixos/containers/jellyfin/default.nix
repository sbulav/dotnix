{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
with lib;
with lib.custom;
let
  householdDnsSettings = lib.custom.dns.resolvedSettings;
  cfg = config.${namespace}.containers.jellyfin;
in
{
  options.${namespace}.containers.jellyfin = with types; {
    enable = mkBoolOpt false "Enable jellyfin nixos-container;";
    host = mkOpt str "jellyfin.sbulav.ru" "The host to serve jellyfin on";
    dataPath = mkOpt str "/tank/jellyfin" "Jellyfin data path on host machine";
    hostAddress = mkOpt str "172.16.64.10" "With private network, which address to use on Host";
    localAddress = mkOpt str "172.16.64.107" "With privateNetwork, which address to use in container";
    secret_file = mkOpt str "secrets/serverz/default.yaml" "SOPS secret to get creds from";
    enableGPU = mkBoolOpt false "Enable GPU device passthrough for hardware video acceleration";
    # Read-only view of the arr-stack library (issue #39). Empty = no mount.
    arrLibraryPath = mkOpt str "" "Host path of the arr media library to bind read-only";
    # Additive: ensure these libraries/paths exist without replacing UI-owned
    # libraries, metadata preferences, or additional paths.
    libraries = mkOpt (attrsOf (submodule {
      options = {
        collectionType = mkOpt (enum [
          "movies"
          "tvshows"
          "homevideos"
        ]) "tvshows" "Jellyfin library content type";
        paths = mkOpt (listOf str) [ ] "Library paths inside the Jellyfin container";
      };
    })) { } "Libraries to create and paths to add through the Jellyfin interface";
    # zanoza's uplink DNS-poisons RKN-blocked metadata hosts (TMDB). .NET
    # honours HTTP(S)_PROXY, so point Jellyfin at sing-box's mixed inbound.
    httpProxy =
      mkOpt str ""
        "HTTP proxy URL for Jellyfin's outbound requests (metadata, plugins); empty = direct";
    # Libraries with realtime monitoring off (IPCAM: thousands of jpgs a day
    # made the inotify watcher burn a core) are re-scanned from the host on a
    # timer instead. Needs the "jellyfin/api_key" secret in secret_file.
    # Libraries laid out as YYYY-MM-DD day folders (IPCAM) only get
    # yesterday's and today's folders refreshed; a whole-library recursive
    # walk of ~65k jpgs pegged all cores and tripped the CPU temp alert.
    scheduledScan = {
      libraries = mkOpt (listOf str) [ ] "Jellyfin library names to refresh on the timer";
      onCalendar = mkOpt str "*:0/15" "systemd OnCalendar expression for the library refresh";
    };
    # 0 (Jellyfin's default) fans scans out over every core; zanoza's 5825U
    # then hits 90+°C during the 12h "Scan Media Library" task.
    scanConcurrency =
      mkOpt int 4
        "LibraryScanFanoutConcurrency/LibraryMetadataRefreshConcurrency enforced on start; 0 = all cores";
    # Jellyfin 12 turns this off on migration. Android TV 0.18.2 sends only
    # the legacy X-MediaBrowser-Token on PlaybackInfo, so playback 401s.
    legacyAuthorization = mkBoolOpt false "EnableLegacyAuthorization enforced on start (legacy X-Emby/X-MediaBrowser auth headers)";
  };
  imports = [
    (import ../shared/shared-adguard-dns-rewrite.nix {
      host = "${cfg.host}";
      rewrite_enabled = cfg.enable;
    })
  ];

  config = mkIf cfg.enable {
    custom.containers.traefik.routes = {
      jellyfin = {
        inherit (cfg) host;
        url = "http://${cfg.localAddress}:8096";
        middlewares = [
          "secure-headers-jellyfin"
          "authelia"
        ];
      };
      "allowedips-jellyfin" = {
        service = "jellyfin";
        inherit (cfg) host;
        url = "http://${cfg.localAddress}:8096";
        middlewares = [
          "secure-headers-jellyfin"
          "allow-lan"
        ];
        clientIPs = [
          "172.16.64.0/24"
          "192.168.80.0/20"
        ];
      };
    };

    custom.security.sops.secrets = {
      # OIDC client secret using standard template
      "jellyfin/oidc_client_secret" = lib.custom.secrets.containers.oidcClientSecret "jellyfin" // {
        sopsFile = lib.snowfall.fs.get-file "${cfg.secret_file}";
      };
    }
    // lib.optionalAttrs (cfg.scheduledScan.libraries != [ ] || cfg.libraries != { }) {
      # Host-side only (library setup and refresh), not bind-mounted.
      "jellyfin/api_key" = {
        sopsFile = lib.snowfall.fs.get-file "${cfg.secret_file}";
      };
    };

    systemd.services.jellyfin-library-setup = mkIf (cfg.libraries != { }) {
      description = "Ensure configured Jellyfin libraries exist";
      wantedBy = [ "multi-user.target" ];
      after = [ "container@jellyfin.service" ];
      wants = [ "container@jellyfin.service" ];
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        LoadCredential = "api_key:${config.sops.secrets."jellyfin/api_key".path}";
        Restart = "on-failure";
        RestartSec = 30;
        TimeoutStartSec = 180;
      };
      path = [
        pkgs.curl
        pkgs.jq
      ];
      script = ''
        base="http://${cfg.localAddress}:8096/Library/VirtualFolders"
        auth="Authorization: MediaBrowser Token=$(cat "$CREDENTIALS_DIRECTORY/api_key")"
        folders=$(curl -sSf --retry 30 --retry-delay 2 --retry-all-errors \
          --retry-max-time 120 --max-time 10 -H "$auth" "$base")
        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (name: library: ''
            name=${lib.escapeShellArg name}
            existing=$(jq -c --arg name "$name" '.[] | select(.Name == $name)' <<<"$folders")
            if [ -z "$existing" ]; then
              encoded=$(jq -nr --arg name "$name" '$name | @uri')
              body=${
                lib.escapeShellArg (
                  builtins.toJSON {
                    LibraryOptions = {
                      EnableRealtimeMonitor = true;
                      PathInfos = map (path: { Path = path; }) library.paths;
                    };
                  }
                )
              }
              curl -sSf --max-time 30 -o /dev/null -X POST -H "$auth" \
                -H 'Content-Type: application/json' --data "$body" \
                "$base?name=$encoded&collectionType=${library.collectionType}&refreshLibrary=true"
            else
              # A same-name library of another type needs a human decision.
              jq -e --arg type ${lib.escapeShellArg library.collectionType} \
                '.CollectionType == $type' <<<"$existing" >/dev/null
              ${lib.concatMapStringsSep "\n" (path: ''
                if ! jq -e --arg path ${lib.escapeShellArg path} \
                  '.Locations | index($path) != null' <<<"$existing" >/dev/null; then
                  body=${
                    lib.escapeShellArg (
                      builtins.toJSON {
                        Name = name;
                        Path = path;
                      }
                    )
                  }
                  curl -sSf --max-time 30 -o /dev/null -X POST -H "$auth" \
                    -H 'Content-Type: application/json' --data "$body" \
                    "$base/Paths?refreshLibrary=true"
                fi
              '') library.paths}
            fi
          '') cfg.libraries
        )}
      '';
    };

    systemd.services.jellyfin-library-refresh = mkIf (cfg.scheduledScan.libraries != [ ]) {
      description = "Refresh selected Jellyfin libraries";
      after = [ "container@jellyfin.service" ];
      requisite = [ "container@jellyfin.service" ];
      path = with pkgs; [
        curl
        jq
      ];
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        LoadCredential = "api_key:${config.sops.secrets."jellyfin/api_key".path}";
      };
      script = ''
        base="http://${cfg.localAddress}:8096"
        auth="Authorization: MediaBrowser Token=$(cat "$CREDENTIALS_DIRECTORY/api_key")"
        refresh() {
          curl -sSf -m 30 -o /dev/null -X POST -H "$auth" \
            "$base/Items/$1/Refresh?Recursive=true&ImageRefreshMode=Default&MetadataRefreshMode=Default&ReplaceAllImages=false&ReplaceAllMetadata=false"
        }
        today=$(date +%F)
        yesterday=$(date -d yesterday +%F)
        folders=$(curl -sSf -m 30 -H "$auth" "$base/Library/VirtualFolders")
        for name in ${lib.escapeShellArgs cfg.scheduledScan.libraries}; do
          id=$(jq -r --arg n "$name" '.[] | select(.Name == $n) | .ItemId' <<<"$folders")
          if [ -z "$id" ]; then
            echo "library '$name' not found" >&2
            continue
          fi
          children=$(curl -sSf -m 30 -H "$auth" "$base/Items?ParentId=$id")
          today_id=$(jq -r --arg d "$today" '.Items[] | select(.Name == $d) | .Id' <<<"$children")
          if [ -z "$today_id" ]; then
            # New day folder not indexed yet (or not a day-folder library):
            # a full walk picks it up, later runs go back to the cheap path.
            refresh "$id"
            echo "refresh requested: $name ($id), full"
            continue
          fi
          yesterday_id=$(jq -r --arg d "$yesterday" '.Items[] | select(.Name == $d) | .Id' <<<"$children")
          for child in $yesterday_id $today_id; do
            refresh "$child"
          done
          echo "refresh requested: $name ($id), day folders $yesterday $today"
        done
      '';
    };
    systemd.timers.jellyfin-library-refresh = mkIf (cfg.scheduledScan.libraries != [ ]) {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.scheduledScan.onCalendar;
        RandomizedDelaySec = "1m";
        Persistent = true;
      };
    };
    networking.nat = {
      enable = true;
      internalInterfaces = [ "ve-jellyfin" ];
      externalInterface = "enp3s0";
    };
    containers.jellyfin = {
      ephemeral = true;
      autoStart = true;

      privateNetwork = true;
      # Need to add 172.16.64.0/18 on router
      hostAddress = "${cfg.hostAddress}";
      localAddress = "${cfg.localAddress}";
      forwardPorts = [
        {
          containerPort = 8096;
          hostPort = 8096;
          protocol = "tcp";
        }
      ];

      allowedDevices = [
        {
          node = "/dev/dri/renderD128";
          modifier = "rw";
        }
      ];
      bindMounts = {
        "${config.sops.secrets."jellyfin/oidc_client_secret".path}" = {
          isReadOnly = true;
        };
        "/var/lib/jellyfin/config/" = {
          hostPath = "${cfg.dataPath}/config/";
          isReadOnly = false;
        };
        "/var/lib/jellyfin/" = {
          hostPath = "${cfg.dataPath}/";
          isReadOnly = false;
        };
        "/var/lib/jellyfin/log/" = {
          "hostPath" = "${cfg.dataPath}/log/";
          isReadOnly = false;
        };
        "/var/lib/jellyfin/video/" = {
          "hostPath" = "/tank/video/";
          isReadOnly = false;
        };
        "/var/lib/jellyfin/video/ipcam" = {
          "hostPath" = "/tank/ipcam";
          isReadOnly = false;
        };
      }
      // lib.optionalAttrs (cfg.arrLibraryPath != "") {
        "/var/lib/jellyfin/media" = {
          hostPath = cfg.arrLibraryPath;
          isReadOnly = true;
        };
      }
      // lib.optionalAttrs cfg.enableGPU {
        "/dev/dri" = {
          hostPath = "/dev/dri";
          isReadOnly = false;
        };
      };

      config =
        { pkgs, ... }:
        {

          # Provides /run/opengl-driver/lib/dri (radeonsi_drv_video.so) for VAAPI.
          hardware.graphics.enable = true;
          systemd.tmpfiles.rules = [
            "d /var/lib/jellyfin 700 jellyfin jellyfin -"
          ];

          environment.systemPackages = lib.optionals cfg.enableGPU [
            pkgs.libva-utils # vainfo, for debugging
          ];

          services.jellyfin = {
            enable = true;
            # The container is ephemeral (tmpfs root): keep the image cache
            # and the transcode dir on the persistent bind mount instead.
            cacheDir = "/var/lib/jellyfin/cache";
          };

          # Add jellyfin user to video/render groups for device access
          users.users.jellyfin.extraGroups = lib.optionals cfg.enableGPU [
            "video"
            "render"
          ];

          systemd.services.jellyfin = lib.mkMerge [
            (lib.mkIf cfg.enableGPU {
              environment = {
                LIBVA_DRIVER_NAME = "radeonsi";
                LIBVA_DRIVERS_PATH = "${pkgs.mesa}/lib/dri";
                # jellyfin's home is /var/empty; without this RADV cannot
                # write its shader cache and recompiles on every transcode.
                XDG_CACHE_HOME = "/var/lib/jellyfin/cache";
              };
            })
            (lib.mkIf (cfg.httpProxy != "") {
              environment = {
                HTTP_PROXY = cfg.httpProxy;
                HTTPS_PROXY = cfg.httpProxy;
                # .NET no_proxy: hostnames and ".suffix" only, no CIDR.
                NO_PROXY = "localhost,127.0.0.1,${cfg.hostAddress},.sbulav.ru";
              };
            })
            {
              preStart =
                let
                  # Upstream 9p4/jellyfin-plugin-sso is archived and has no
                  # .NET 10 build; MaxRink's fork keeps its GUID and config
                  # schema and targets Jellyfin 12.
                  sso-authentication-plugin = pkgs.fetchzip {
                    stripRoot = false;
                    url = "https://github.com/MaxRink/jellyfin-plugin-sso/releases/download/v6.4.0.0/sso-auth_6.4.0.0.zip";
                    hash = "sha256-2RmsHatpx7SGfkU9p+iMpGe1zceF3BZ541IgX0yiQ3M=";
                  };
                  # Jellyfin 12 build of the КиноПоиск metadata provider. Same
                  # GUID and assembly as the old LinFor/skrashevich plugin, so
                  # Jellyfin.Plugin.Kinopoisk.xml carries over.
                  kinopoisk-plugin = pkgs.fetchzip {
                    stripRoot = false;
                    url = "https://github.com/bibibi-Matrix/jellyfin-plugin-kinopoisk/releases/download/v12.1.0.1/jellyfin-plugin-kinopoisk_12.1.0.1.zip";
                    hash = "sha256-mEEFxesGS7mEYJ3YrgOtar2iFUyiZu0gF8mF6pZUpmc=";
                  };
                  # The release zip has no meta.json; without one Jellyfin
                  # synthesizes a manifest with no name or ABI. autoUpdate is
                  # off because Nix owns the plugin version.
                  kinopoiskManifest = pkgs.writeText "kinopoisk-meta.json" (
                    builtins.toJSON {
                      category = "Metadata";
                      guid = "33e6d249-648f-44cd-a9ce-497be06c08df";
                      name = "КиноПоиск";
                      overview = "Информация о фильмах и сериалах с КиноПоиска";
                      description = "Загружает рейтинги, описания, актёров, трейлеры и т.д. с сайта КиноПоиск.";
                      owner = "bibibi-Matrix";
                      version = "12.1.0.1";
                      targetAbi = "12.1.0.0";
                      timestamp = "2026-11-20T16:46:09Z";
                      changelog = "";
                      status = "Active";
                      autoUpdate = false;
                      assemblies = [ ];
                    }
                  );
                  ssoConfig = pkgs.writeTextFile {
                    name = "SSO-Auth.xml";
                    text = ''
                      <?xml version="1.0" encoding="utf-8"?>
                      <PluginConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
                        <SamlConfigs />
                        <OidConfigs>
                          <item>
                            <key>
                              <string>authelia</string>
                            </key>
                            <value>
                              <PluginConfiguration>
                                <OidEndpoint>https://${config.${namespace}.containers.authelia.host}</OidEndpoint>
                                <OidClientId>jellyfin</OidClientId>
                                <OidSecret></OidSecret>
                                <OidSecretFile>${config.sops.secrets."jellyfin/oidc_client_secret".path}</OidSecretFile>
                                <Enabled>true</Enabled>
                                <EnableAuthorization>true</EnableAuthorization>
                                <EnableAllFolders>true</EnableAllFolders>
                                <EnabledFolders />
                                <AdminRoles>
                                  <string>jellyfin-admins</string>
                                  <string>admins</string>
                                </AdminRoles>
                                <Roles>
                                  <string>jellyfin-users</string>
                                  <string>dev</string>
                                </Roles>
                                <EnableFolderRoles>false</EnableFolderRoles>
                                <EnableLiveTvRoles>false</EnableLiveTvRoles>
                                <EnableLiveTv>false</EnableLiveTv>
                                <EnableLiveTvManagement>false</EnableLiveTvManagement>
                                <LiveTvRoles />
                                <LiveTvManagementRoles />
                                <FolderRoleMappings />
                                <RoleClaim>groups</RoleClaim>
                                <OidScopes>
                                  <string>groups</string>
                                </OidScopes>
                                <CanonicalLinks></CanonicalLinks>
                                <DisableHttps>false</DisableHttps>
                                <DisablePushedAuthorization>true</DisablePushedAuthorization>
                                <DoNotValidateEndpoints>false</DoNotValidateEndpoints>
                                <DoNotValidateIssuerName>false</DoNotValidateIssuerName>
                                <LogoutUrl>https://${config.${namespace}.containers.authelia.host}/logout</LogoutUrl>
                              </PluginConfiguration>
                            </value>
                          </item>
                        </OidConfigs>
                      </PluginConfiguration>
                    '';
                    executable = false;
                  };

                  brandingConfig = pkgs.writeTextFile {
                    name = "brandingConfig.xml";
                    text = ''
                      <?xml version="1.0" encoding="utf-8"?>
                      <BrandingOptions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
                        <LoginDisclaimer>&lt;form action="https://${cfg.host}/sso/OID/start/authelia"&gt;
                        &lt;button class="raised block emby-button button-submit"&gt;
                          Sign in with SSO
                        &lt;/button&gt;
                      &lt;/form&gt;</LoginDisclaimer>
                        <CustomCss>a.raised.emby-button {
                        padding: 0.9em 1em;
                        color: inherit !important;
                      }

                      .disclaimerContainer,
                      .loginDisclaimerContainer {
                        display: block;
                      }</CustomCss>
                        <SplashscreenEnabled>true</SplashscreenEnabled>
                      </BrandingOptions>
                    '';
                    executable = false;
                  };
                in
                ''
                  # Setting up SSO integration (the plugin reads OidSecretFile)
                  mkdir -p /var/lib/jellyfin/plugins/configurations
                  cat ${ssoConfig} > /var/lib/jellyfin/plugins/configurations/SSO-Auth.xml
                  cat ${brandingConfig} > /var/lib/jellyfin/config/branding.xml

                  # Cap scan parallelism (Dashboard edits last until restart)
                  if [ -f /var/lib/jellyfin/config/system.xml ]; then
                    sed -i -E 's#<(LibraryScanFanoutConcurrency|LibraryMetadataRefreshConcurrency)>[0-9]+<#<\1>${toString cfg.scanConcurrency}<#' \
                      /var/lib/jellyfin/config/system.xml
                    sed -i -E 's#<EnableLegacyAuthorization>(true|false)<#<EnableLegacyAuthorization>${lib.boolToString cfg.legacyAuthorization}<#' \
                      /var/lib/jellyfin/config/system.xml
                  fi

                  # Setting up SSO plugin
                  rm -rf /var/lib/jellyfin/plugins/sso-authentication-plugin
                  mkdir -p /var/lib/jellyfin/plugins/sso-authentication-plugin
                  cp ${sso-authentication-plugin}/* /var/lib/jellyfin/plugins/sso-authentication-plugin/
                  chmod -R 770 /var/lib/jellyfin/plugins/sso-authentication-plugin

                  # Setting up КиноПоиск plugin; drop the 10.10 build Jellyfin
                  # installed from its catalog, which 12 refuses to load.
                  rm -rf /var/lib/jellyfin/plugins/КиноПоиск_* /var/lib/jellyfin/plugins/kinopoisk
                  mkdir -p /var/lib/jellyfin/plugins/kinopoisk
                  cp ${kinopoisk-plugin}/* /var/lib/jellyfin/plugins/kinopoisk/
                  cp ${kinopoiskManifest} /var/lib/jellyfin/plugins/kinopoisk/meta.json
                  chmod -R 770 /var/lib/jellyfin/plugins/kinopoisk
                '';
            }
          ];

          networking = {
            firewall = {
              enable = true;
              # https://jellyfin.org/docs/general/networking/index.html#port-bindings
              allowedTCPPorts = [
                8096
                8920
              ];
              allowedUDPPorts = [
                1900
                7359
              ];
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
