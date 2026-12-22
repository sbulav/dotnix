set -eu

# Run the service against snapshots, advancing one poll per sleep.
headset=00:11:22:33:44:55
bluetoothctl() {
  case "$1" in
    info) echo 'Connected: yes' ;;
    disconnect) echo "$2" >> "$events" ;;
    *) exit 1 ;;
  esac
}

pw-dump() {
  case "$state" in
    missing) echo '[{"type":"PipeWire:Interface:Core"}]'; return ;;
    unavailable) return 1 ;;
  esac
  cat <<JSON
[{"type":"PipeWire:Interface:Core"},
 {"type":"PipeWire:Interface:Node","info":{"state":"$state","props":{
    "node.name": "bluez_output.00_11_22_33_44_55.1",
    "media.class":"Audio/Sink","api.bluez5.address":"$headset","api.bluez5.profile":"a2dp-sink"}}}]
JSON
}

busctl() {
  if [[ $transport == intermittent ]]; then
    if (( poll == 4 )); then echo '{"data":[{}]}'; return; fi
    local transport=pending
  fi
  cat <<JSON
{"data":[{"/org/bluez/hci1/dev_$device/sep3/fd0":{"org.bluez.MediaTransport1":{
  "Device":{"data":"/org/bluez/hci1/dev_$device"},
  "UUID":{"data":"0000110a-0000-1000-8000-00805f9b34fb"},
  "State":{"data":"$transport"}}}}]}
JSON
}

sleep() {
  (( ++poll < polls )) || exit 0
}

events=$(mktemp)
trap 'unlink "$events"' EXIT
scenario() {
  local state=$1 transport=$2 polls=$3 expected=$4 device=${5:-00_11_22_33_44_55} poll=0
  : > "$events"
  # shellcheck disable=SC1090
  (source "${service:?}" "$headset")
  if [[ $(cat "$events") != "$expected" ]]; then
    echo "Unexpected disconnects for $* (got $(cat "$events"))" >&2
    exit 1
  fi
}

scenario running pending 8 "$headset"
scenario running active 16 ""
scenario suspended idle 16 ""
scenario suspended pending 8 ""
scenario running intermittent 10 ""
scenario running pending 8 "" AA_BB_CC_DD_EE_FF
scenario unavailable idle 16 ""
scenario missing idle 15 "$headset"
