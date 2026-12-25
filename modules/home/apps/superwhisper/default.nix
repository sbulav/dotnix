{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.superwhisper;
  inherit (config.custom.superwhisper) alternateMic;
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

      # "ru" selects Parakeet, which detects Russian and English by itself.
      # Offline "auto" and "en" select Cohere, which has no Russian.
      superwhisper general set language '"ru"' >/dev/null

      # A fresh install defaults to cloud. Let the daemon download the
      # selected language's models.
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

  # Record one dictation from another microphone. --device applies to that
  # recording only, so the system and Superwhisper defaults stay as they are.
  alternateMicToggle = pkgs.writeShellApplication {
    name = "superwhisper-alternate-mic";
    runtimeInputs = [
      cfg.package
      pkgs.coreutils
      pkgs.jq
      pkgs.libnotify
      pkgs.pipewire
    ];
    text = ''
      card=${lib.escapeShellArg "alsa_card.${toString alternateMic}"}
      source=${lib.escapeShellArg "alsa_input.${toString alternateMic}.analog-stereo"}

      fail() {
        notify-send Superwhisper "$1"
        exit 1
      }

      if [[ $(superwhisper status | jq -r .phase) == recording ]]; then
        exec superwhisper stop
      fi

      # "devices" lists a new source before the daemon accepts it. "audio show"
      # does not, so recording can start as soon as it reports the source.
      source_ready() {
        superwhisper audio show \
          | jq -e --arg name "$source" 'any(.devices[]; .name == $name)' >/dev/null
      }

      # The card's profile may be off, which hides its source. Enable it
      # without saving, so the stored profile returns on the next login.
      if ! source_ready; then
        device=$(pw-dump | jq -r --arg name "$card" '
          first(.[] | select(.info.props["device.name"]? == $name)
            | [.id, (.info.params.EnumProfile[]
                | select(.name == "input:analog-stereo") | .index)]
            | @tsv) // empty')
        [[ -n $device ]] || fail "Alternate microphone is not connected"
        read -r id profile <<<"$device"
        pw-cli set-param "$id" Profile "{ index: $profile, save: false }" >/dev/null

        for _ in {1..40}; do
          source_ready && break
          sleep 0.05
        done
        source_ready || fail "Alternate microphone did not start"
      fi

      exec superwhisper start --device "$source"
    '';
  };
in
{
  imports = [ inputs.superwhisper.homeManagerModules.default ];

  options.custom.superwhisper.alternateMic = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "usb-046d_HD_Pro_Webcam_C920_01C174EF-02";
    description = ''
      ALSA card name, without the `alsa_card.` prefix, of a second microphone.
      F9 then toggles a dictation from it. Other
      dictation shortcuts keep using the default source.
    '';
  };

  config = lib.mkIf cfg.enable {
    systemd.user.services.superwhisper.Service.ExecStartPost = lib.getExe configure;

    # Superwhisper's shortcut installer expects a writable Omarchy bindings.lua.
    custom.desktop.hyprland.keybindings.extra =
      lib.optionals config.custom.desktop.hyprland.enable [
        ''desktopInput.bindHold("ALT + slash", "${exe} start", "${exe} stop")''
        ''hl.bind("SUPER + CONTROL + X", hl.dsp.exec_cmd("${exe} record"), { description = "Toggle dictation" })''
      ]
      ++
        lib.optional (config.custom.desktop.hyprland.enable && alternateMic != null)
          ''hl.bind("F9", hl.dsp.exec_cmd("${lib.getExe alternateMicToggle}"), { description = "Toggle dictation (alternate microphone)" })'';
  };
}
