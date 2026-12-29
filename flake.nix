{
  description = "Sbulav nix config";

  inputs = {
    # Nixpkgs
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

    unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Home manager
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pre-built nix-index database (weekly) for comma + command-not-found
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    wallpapers-nix = {
      url = "github:sbulav/wallpapers-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Lian Li Galahad II LCD pump control (glc), used by the galahad-lcd
    # home addon on mz.
    galahad-linux-control = {
      url = "github:sbulav/galahad-linux-control";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Woomer: Wayland zoomer (personal fork with HiDPI/scaling fixes).
    # Intentionally NOT following our nixpkgs: woomer pins its own
    # nixpkgs-unstable + crane for the raylib/bindgen build.
    woomer.url = "github:sbulav/woomer";

    superwhisper = {
      url = "github:superultrainc/superwhisper-linux-releases";
      inputs.nixpkgs.follows = "unstable";
    };

    # Herdr: terminal multiplexer for AI coding agents.
    herdr = {
      url = "github:herdrdev/herdr/v0.9.5";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Herdr-remote relay + web app with native session lifecycle and
    # structured Claude Code/OpenCode output. Plain source repo (not a flake);
    # packaged in packages/herdr-relay and served by the home module.
    herdr-remote = {
      url = "github:sbulav/herdr-relay";
      flake = false;
    };

    # Noctalia v5 desktop shell (issue #37, mz trial). Pinned to the `cachix`
    # branch: CI pushes main there only after the build is in the official
    # cachix, so every pin has cache hits. Intentionally NOT following our
    # nixpkgs — a follows override changes every derivation hash and kills
    # those cache hits (nixpkgs' own noctalia-shell is the dead quickshell v4).
    noctalia.url = "github:noctalia-dev/noctalia/cachix";

    # Sops (Secrets)
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # System Deployment
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    import ./flake {
      inherit inputs;
      root = ./.;
    };
}
