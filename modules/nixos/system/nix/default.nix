{
  options,
  config,
  pkgs,
  lib,
  ...
}:
with lib;
with lib.custom;
let
  cfg = config.system.nix;
  withPriority = cacheServer: "${cacheServer.url}?priority=${toString cacheServer.priority}";
  beezAddress = lib.custom.dns.hosts.beez;
  beezHosts = pkgs.writeText "beez-cache-known-hosts" ''
    ${beezAddress} ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAjtFK9KhFpWd5YMhD+rw9T3w56gq7VnoIcag6++mH3n
  '';
  sshOptions = "-F /dev/null -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${beezHosts}";
  destination = "${config.custom.user.name}@${beezAddress}";
in
{
  options.system.nix = with types; {
    enable = mkBoolOpt true "Whether or not to manage nix configuration.";
    beezCache = mkBoolOpt false "Prefer beez and keep this host's deployed system rooted there over SSH";
    noctaliaCache = mkBoolOpt false "Use the official binary cache for the pinned Noctalia flake";

    default-substituter = {
      url = mkOpt str "https://cache.nixos.org" "The url for the substituter.";
      key =
        mkOpt str "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          "The trusted public key for the substituter.";
    };

    cache-servers = mkOpt (listOf (submodule {
      options = {
        url = mkOpt str "" "Cache server URL";
        key = mkOpt str "" "Cache server public key";
        priority = mkOpt int 10 "Substituter priority (lower = higher priority)";
      };
    })) [ ] "Additional binary cache servers to use as substituters";
  };

  config = mkIf cfg.enable {
    system.nix.cache-servers =
      optional cfg.beezCache {
        url = "http://beez.sbulav.ru:5000";
        key = "beez.sbulav.ru:g3AGSm7ZgXhEvJCO/z7TPsykfj/F+aHGO4h7QcUGTD8=";
        priority = 5;
      }
      ++ optional cfg.noctaliaCache {
        url = "https://noctalia.cachix.org";
        key = "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4=";
        priority = 12;
      };

    # Publish only a persistent, running system. deploy-rs wraps the system in
    # another store path, so compare the resolved activation scripts.
    systemd.services.nix-cache-deployed = mkIf cfg.beezCache {
      description = "Retain this host's deployed NixOS closure on beez";
      after = [ "network-online.target" ];
      path = [
        config.nix.package
        pkgs.coreutils
        pkgs.openssh
      ];
      environment.NIX_SSHOPTS = sshOptions;
      serviceConfig = {
        Type = "oneshot";
        User = config.custom.user.name;
        TimeoutStartSec = "1h";
        Nice = 10;
      };
      script = ''
        set -euo pipefail
        host=${escapeShellArg config.networking.hostName}
        dest=${escapeShellArg destination}
        system=$(readlink -e /run/current-system)
        [[ "$system/activate" == "$(readlink -e /nix/var/nix/profiles/system/activate)" ]] || exit 0
        [[ "$system" =~ ^/nix/store/[a-z0-9]{32}-nixos-system-[a-zA-Z0-9._+-]+$ ]] || exit 1
        root=".local/state/nix-cache-deployed/$host"
        previous=$(ssh ${sshOptions} "$dest" "readlink -e '$root' || true")
        [[ "$previous" != "$system" ]] || exit 0
        # Local builds lack cache signatures. Only push the root-owned active
        # closure to the pinned host as its existing trusted Nix user.
        nix copy --no-check-sigs --to "ssh-ng://$dest" "$system"
        # A rollback or another switch may have completed during the copy.
        [[ "$system" == "$(readlink -e /run/current-system)" ]] || exit 0
        [[ "$system/activate" == "$(readlink -e /nix/var/nix/profiles/system/activate)" ]] || exit 0
        ssh ${sshOptions} "$dest" \
          "mkdir -p .local/state/nix-cache-deployed && nix-store --realise --add-root '$root' '$system'"
      '';
    };
    systemd.timers.nix-cache-deployed = mkIf cfg.beezCache {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitInactiveSec = "30min";
        RandomizedDelaySec = "1min";
      };
    };

    environment.systemPackages = with pkgs; [
      cachix
      deploy-rs
      gcc
      nix-prefetch-git
      nixfmt
      nvd
    ];

    nix =
      let
        users = [
          "root"
          config.custom.user.name
        ];
      in
      {
        settings = {
          allowed-users = users;
          auto-optimise-store = true;
          builders-use-substitutes = true;
          connect-timeout = 5;
          download-attempts = 1;
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          fallback = true;
          http-connections = 50;
          keep-going = true;
          keep-outputs = true;
          log-lines = 50;
          narinfo-cache-positive-ttl = mkIf cfg.beezCache 86400;
          sandbox = "relaxed";
          stalled-download-timeout = 10;
          trusted-users = users;
          warn-dirty = false;
          substituters =
            # Add custom cache servers first (checked before public caches)
            (optionals (cfg.cache-servers != [ ]) (map withPriority cfg.cache-servers)) ++ [
              "https://dotnix.cachix.org?priority=10"
              "https://cache.nixos.org?priority=20"
              # "https://nix-community.cachix.org"
              # "https://nixpkgs-unfree.cachix.org"
              # "https://numtide.cachix.org"
              # "https://wezterm.cachix.org"
            ];

          trusted-public-keys =
            # Add custom cache server keys
            (optionals (cfg.cache-servers != [ ]) (map (cs: cs.key) cfg.cache-servers)) ++ [
              "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
              "dotnix.cachix.org-1:/T5Rhb8DkIIAU5wwL2YnMqMsNUkIcOxCIaHUKSaLAVs="
              # "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
              # "nixpkgs-unfree.cachix.org-1:hqvoInulhbV4nJ9yJOEr+4wxhDV4xq2d1DK7S6Nj6rs="
              # "numtide.cachix.org-1:2ps1kLBUWjxIneOy1Ik6cQjb41X0iXVXeHigGmycPPE="
              # "wezterm.cachix.org-1:kAbhjYUC9qvblTE+s7S+kl5XM1zVa4skO+E/1IDWdH0="
            ];
        };

        gc = {
          automatic = true;
          dates = "weekly";
          options = "--delete-older-than 7d";
        };

        # Keep builds from starving interactive work.
        daemonCPUSchedPolicy = mkDefault "batch";
        daemonIOSchedClass = mkDefault "best-effort";
        daemonIOSchedPriority = mkDefault 7;

        # flake-utils-plus
        generateRegistryFromInputs = true;
        generateNixPathFromInputs = true;
        linkInputs = true;
      };

    system.activationScripts.diff = {
      supportsDryActivation = true;
      text = ''
        ${pkgs.nvd}/bin/nvd --nix-bin-dir=${pkgs.nix}/bin diff /run/current-system "$systemConfig"
      '';
    };
  };
}
