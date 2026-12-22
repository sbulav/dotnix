# A sink can still look running after WirePlumber failed to acquire it.
# Match the local A2DP source transport for this headset, on any adapter.
pending_playback() {
  busctl --system --timeout=2s --json=short call org.bluez / \
    org.freedesktop.DBus.ObjectManager GetManagedObjects |
    jq -e --arg device "/dev_${1//:/_}" '
      [.data[0][]["org.bluez.MediaTransport1"] | select(
        .UUID.data == "0000110a-0000-1000-8000-00805f9b34fb" and
        (.Device.data | endswith($device))
      ) | .State.data] == ["pending"]
    ' >/dev/null
}

declare -A missing pending
for mac in "$@"; do
  missing[$mac]=0
  pending[$mac]=0
done
while :; do
  for mac in "$@"; do
    if ! bluetoothctl info "$mac" | grep -q 'Connected: yes'; then
      missing[$mac]=0
      pending[$mac]=0
      # A classic page gives up after ~5s, but BlueZ then falls back to an LE
      # connect (LE Audio headsets advertise) that runs ~45s and answers every
      # retry with br-connection-busy. Disconnect cancels the pending attempt.
      timeout 6 bluetoothctl connect "$mac" >/dev/null 2>&1 || true
      bluetoothctl info "$mac" | grep -q 'Connected: yes' \
        || bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
      continue
    fi

    # A failed probe is inconclusive. Only a valid graph can show a missing sink.
    sink=$(pw-dump | jq -er --arg mac "${mac^^}" '
      if any(.[]; .type == "PipeWire:Interface:Core") then
        first(.[] | select(.info.props["media.class"] == "Audio/Sink" and
          .info.props["api.bluez5.address"] == $mac) | .info.state) // "missing"
      else empty end
    ') || sink=unknown

    if [[ $sink == missing ]]; then
      pending[$mac]=0
      # Only control channels survived. Allow ~30s for the sink to appear.
      (( ++missing[$mac] >= 15 )) || continue
    elif [[ $sink == running ]] && pending_playback "${mac^^}"; then
      missing[$mac]=0
      # Pending is normal during startup. Require ~10s of stalled playback.
      (( ++pending[$mac] >= 6 )) || continue
    else
      missing[$mac]=0
      pending[$mac]=0
      continue
    fi

    echo "Reconnecting $mac (sink=$sink, missing=${missing[$mac]}, pending=${pending[$mac]})"
    missing[$mac]=0
    pending[$mac]=0
    bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
  done
  sleep 2
done
