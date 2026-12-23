{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.superwhisper;
  exe = lib.getExe cfg.package;
  noctalia = config.custom.desktop.addons.noctalia;
  meterEnabled = noctalia.enable && noctalia.micVuMeter.enable;
  configure = pkgs.writeShellApplication {
    name = "superwhisper-configure";
    runtimeInputs = [
      cfg.package
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      # The upstream unit is Type=simple. Wait for its socket before using
      # the CLI, which otherwise tries to start the service itself.
      until [[ -S "$XDG_RUNTIME_DIR/superwhisper/control.sock" ]]; do
        sleep 0.1
      done

      # A fresh install defaults to cloud. Let the daemon download the
      # selected language's models and remember language changes across logins.
      mode=$(superwhisper models show | jq -er .processing)
      if [[ $mode == cloud ]]; then
        superwhisper models select offline --prepare >/dev/null
      fi

      # Paste the spoken text atomically, including in XWayland terminals.
      superwhisper general set autoPasteEnabled true >/dev/null
      superwhisper general set linux.textCommit false >/dev/null
      superwhisper general set linux.writingStyle '"voice"' >/dev/null
      superwhisper general set linux.historyEnabled false >/dev/null
      superwhisper audio set defaultPlaybackBehavior '"pause"' >/dev/null
      superwhisper audio set showRecordingIndicator ${lib.boolToString (!meterEnabled)} >/dev/null
    '';
  };

  # Offline English and Russian use different models. Automatic detection
  # on the English model doesn't cover Russian.
  switchLanguage = pkgs.writeShellApplication {
    name = "superwhisper-switch-language";
    runtimeInputs = [
      cfg.package
      pkgs.jq
      pkgs.libnotify
    ];
    text = ''
      current=$(superwhisper general show | jq -er .config.language)
      if [[ $current == ru ]]; then
        superwhisper general set language '"en"' >/dev/null
        notify-send Superwhisper English
      else
        superwhisper general set language '"ru"' >/dev/null
        notify-send Superwhisper Russian
      fi
    '';
  };
in
{
  imports = [ inputs.superwhisper.homeManagerModules.default ];

  config = lib.mkIf cfg.enable {
    systemd.user.services.superwhisper.Service.ExecStartPost = lib.getExe configure;

    # Superwhisper's shortcut installer expects a writable Omarchy bindings.lua.
    custom.desktop.hyprland.keybindings.extra = lib.mkIf config.custom.desktop.hyprland.enable [
      ''desktopInput.bindHold("ALT + slash", "${exe} start", "${exe} stop")''
      ''hl.bind("SUPER + CONTROL + X", hl.dsp.exec_cmd("${exe} record"), { description = "Toggle dictation" })''
      ''hl.bind("SUPER + CONTROL + SHIFT + X", hl.dsp.exec_cmd("${lib.getExe switchLanguage}"), { description = "Switch dictation language (EN/RU)" })''
    ];
  };
}
