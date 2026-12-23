# fj-ex: Forgejo Actions CLI (job logs, rerun, cancel, wait).
#
# fj (forgejo-cli) covers issues and pull requests but only lists Actions
# tasks; fj-ex adds job logs, rerun, cancel and wait.
#
# fj-ex sends a token from the environment to whichever host a command targets,
# but looks keys.json up by host. So the sops-managed token (secrets/sab, key
# forgejo_token) is rendered into keys.json under cfg.host: it never lands in
# the Nix store, and a command aimed at another host gets no token. Do not
# export FORGEJO_TOKEN; it overrides that lookup.
#
# This is not the keys.json that fj reads (modules/home/tools/fj): the two
# tools compute different data directories.
{
  lib,
  config,
  pkgs,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf types;
  inherit (lib.custom) mkOpt;

  cfg = config.custom.tools.fj-ex;

  # BaseDirs::data_dir() + "Cyborus/forgejo-cli/data"
  dataHome =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "${config.home.homeDirectory}/Library/Application Support"
    else
      config.xdg.dataHome;

  wrapper = pkgs.writeShellScriptBin "fj-ex" ''
    export FJ_FALLBACK_HOST="''${FJ_FALLBACK_HOST:-${cfg.host}}"
    exec ${lib.getExe pkgs.custom.fj-ex} "$@"
  '';
in
{
  options.custom.tools.fj-ex = {
    enable = mkEnableOption "fj-ex (Forgejo Actions CLI: logs, rerun, cancel, wait)";
    host =
      mkOpt types.str "forgejo.pyn.ru"
        "Forgejo host the stored token belongs to. Also exported as FJ_FALLBACK_HOST, used when a command names no host and the git remote is not a Forgejo remote.";
  };

  config = mkIf cfg.enable {
    sops.secrets.forgejo_token = {
      sopsFile = lib.snowfall.fs.get-file "secrets/sab/default.yaml";
    };

    sops.templates."fj-ex-keys.json" = {
      content = builtins.toJSON {
        hosts.${cfg.host}.token = config.sops.placeholder.forgejo_token;
      };
      path = "${dataHome}/Cyborus/forgejo-cli/data/keys.json";
      mode = "0600";
    };

    home.packages = [ wrapper ];
  };
}
