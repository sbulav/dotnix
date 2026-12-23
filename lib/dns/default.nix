# Household DNS data only: both resolvers publish the same split-DNS answers.
#
# Every module and host that needs one of these addresses reads it from here;
# the `household-dns` check asserts the AdGuard containers actually serve the
# resolver addresses advertised below.
{ lib, ... }:
let
  hosts = {
    zanoza = "192.168.89.207";
    beez = "192.168.92.194";
    mz = "192.168.89.200";
  };
  # The address each host's resolver is reached at: zanoza's AdGuard container
  # is routed directly (the router routes 172.16.64.0/18 to zanoza), beez's is
  # port-forwarded from its LAN address.
  resolverAddresses = {
    zanoza = "172.16.64.104";
    inherit (hosts) beez;
  };
  resolvers = [
    resolverAddresses.zanoza
    resolverAddresses.beez
  ];
  # Traefik and Authelia live on zanoza; every published service name resolves
  # there, whichever host runs the backend. Grafana is the exception: beez
  # publishes it with its own Traefik so dashboards stay reachable while
  # zanoza or the work site is down (see `beezIngressNames`).
  ingress = hosts.zanoza;
  ingressNames = [
    "authelia"
    "flood"
    "herdr"
    "herdr-relay"
    "home"
    "immich"
    "jellyfin"
    "opencloud"
    "prometheus"
    "prowlarr"
    "qbittorrent"
    "radarr"
    "sing-box"
    "sonarr"
    "traefik"
  ];
  beezIngressNames = [
    "grafana"
    "sing-box-beez"
  ];
  # Both AdGuards query both MikroTiks in parallel for these names.
  # Each router learns the returned IPs for its own transparent proxy.
  openaiDomains = [
    "chatgpt.com"
    "openai.com"
    "oaistatic.com"
    "oaiusercontent.com"
    "oaistatsig.com"
    "openaimerge.com"
    "chat.com"
    "sora.com"
    "oai.com"
    "openaiapi-site.azureedge.net"
    "openaipublic.blob.core.windows.net"
    "openaiassets.blob.core.windows.net"
    "chatgpt.livekit.cloud"
    "cdn.workos.com"
    "forwarder.workos.com"
    "frontend-apps-multi-region.workos.com"
    "images.workoscdn.com"
    "setup.workos.com"
    "workos.imgix.net"
  ];
  # Also intercept Claude downloads and assets on shared CDNs. Only the
  # transparent inbound rejects these names, so explicit proxies still work.
  claudeDomains = [
    "anthropic.com"
    "claude.ai"
    "claude.com"
    "claudeusercontent.com"
    "claudeassets.com"
  ];
  proxyZones = lib.concatStringsSep "/" ([ "googlevideo.com" ] ++ openaiDomains ++ claudeDomains);
  # TMDB's image CDN (BunnyCDN) geo-answers Russian resolvers (Yandex,
  # Cloudflare's local PoP) with 127.0.0.1, yet its edges serve this uplink
  # fine; browsers load Radarr Discover posters straight from it. Quad9 over
  # DoH answers with a real edge.
  domainUpstreams = [
    "[/${proxyZones}/]192.168.92.1"
    "[/${proxyZones}/]192.168.89.1"
    "[/image.tmdb.org/]https://dns.quad9.net/dns-query"
  ];
in
{
  dns = {
    inherit
      hosts
      resolverAddresses
      resolvers
      ingress
      domainUpstreams
      openaiDomains
      claudeDomains
      ;
    resolvedSettings = {
      DNS = lib.concatStringsSep " " resolvers;
      FallbackDNS = "";
      Domains = "~.";
    };
    hostMappings =
      (map (name: {
        hostname = "${name}.sbulav.ru";
        ip = ingress;
      }) ingressNames)
      ++ (map (name: {
        hostname = "${name}.sbulav.ru";
        ip = hosts.beez;
      }) beezIngressNames)
      ++
        lib.concatMap
          (name: [
            {
              hostname = name;
              ip = hosts.${name};
            }
            {
              hostname = "${name}.sbulav.ru";
              ip = hosts.${name};
            }
          ])
          [
            "beez"
            "mz"
          ];
  };
}
