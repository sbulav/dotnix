{
  config,
  lib,
  pkgs,
  ...
}:
with lib.custom;
{
  custom = {
    user = {
      enable = true;
    };

    ai = {
      # Vendor installer puts agy in ~/.local/bin and self-updates it there.
      antigravity = {
        enable = true;
        binary = "${config.home.homeDirectory}/.local/bin/agy";
      };
      claude = enabled;
      codex = enabled;
      mcp-k8s-go = enabled;

      opencode = {
        enable = true;
        # Default to the free self-hosted GLM-5.3 Flash (pyn.ru gateway);
        # direct Anthropic provider stays available alongside hhdev-* for
        # work-token models.
        settings = {
          model = "hhdev-glm5-fp8/zai-org/GLM-5.3-Flash";
          # Keep the direct-account small model until Haiku 5.5 is verified
          # on this host; gateway access does not establish direct access.
          small_model = "anthropic/claude-haiku-4-5-20251001";
          # Add direct Anthropic provider alongside hhdev-* providers
          providers = {
            anthropic = {
              package = "@opencode/ai/providers/anthropic";
              name = "Anthropic";
              models = (import ../../../modules/home/ai/shared/models.nix).anthropic // {
                "claude-haiku-4-5-20251001" = {
                  name = "Claude Haiku 4.5";
                };
              };
            };
          };
        };
      };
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

    desktop.addons.wezterm = enabled;

    tools = {
      cli = enabled;
      direnv = disabled;
      gh = enabled;
      git = {
        enable = true;
        enableSigning = true;
        # Sign with the YubiKey key; gpg-smart-sign swaps in the local fallback
        # key automatically when the YubiKey is not plugged in.
        signingKey = "15DB4B4A58D027CB73D0E911D06334BAEC6DC034";
        gpgProgram = "${pkgs.custom.gpg-smart-sign}/bin/gpg-smart-sign";
      };
      k9s = enabled;
      sqlite-jira = enabled;
      fj = enabled;
      fj-ex = enabled;
    };

    security = {
      gpg = {
        enable = true;
        yubikeyKeyId = "15DB4B4A58D027CB73D0E911D06334BAEC6DC034";
      };
      openconnect = {
        enable = true;
      };
      sops = {
        enable = true;
        # Decrypt secrets/sab/default.yaml to ~/.ssh/sops-env-credentials;
        # myvpn sources this file when credentials are absent from its environment.
        commonSecrets.enableCredentials = true;
        profile = "home";
      };
      vault = enabled;
    };
  };

  home = {
    file."Pictures/screenshots/.keep".text = "";
    packages = with pkgs; [
      iina
      neovim
    ];
    sessionPath = [ "$HOME/bin" ];
  };

  xdg.configFile = {
    fish = {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/fish";
      force = true;
    };

    nvim = {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/nvim";
      force = true;
    };
  };

  # ======================== DO NOT CHANGE THIS ========================
  home.stateVersion = "26.05";
  # ======================== DO NOT CHANGE THIS ========================
}
