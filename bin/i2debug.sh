#!/bin/bash
# Start CCP4i2 from Terminal with everything it prints saved to a file, and
# optional switches for diagnosing report pages that do not draw.
#
#   bash i2debug.sh                 normal start, output saved
#   bash i2debug.sh --no-gpu        report pages drawn without the graphics card
#   bash i2debug.sh --inspect       report pages can be inspected from Chrome at
#                                   http://localhost:9222 (console, network, elements)
#   bash i2debug.sh --all-js        also log ordinary JavaScript messages
# Switches can be combined. The output goes to ~/ccp4i2-debug/session-<time>.log;
# JavaScript errors and render-process stops go to ~/.CCP4I2/logs/report_view.log.

HERE="$(cd "$(dirname "$0")" && pwd -P)"
CCP4DIR="${CCP4_ROOT:-$CCP4}"
if [ -z "$CCP4DIR" ] || [ ! -x "$CCP4DIR/bin/ccp4i2" ]; then
  d="$HERE"
  while [ "$d" != "/" ]; do
    if [ -x "$d/bin/ccp4i2" ] && [ -f "$d/bin/ccp4.setup-sh" ]; then CCP4DIR="$d"; break; fi
    d="$(dirname "$d")"
  done
fi
[ -x "$CCP4DIR/bin/ccp4i2" ] || { echo "Could not find CCP4 (no bin/ccp4i2 above $HERE). Put CCP4_ROOT=/path/to/ccp4 in front of the command."; exit 1; }

for arg in "$@"; do
  case "$arg" in
    --no-gpu)  export QTWEBENGINE_CHROMIUM_FLAGS="$QTWEBENGINE_CHROMIUM_FLAGS --disable-gpu" ;;
    --inspect) export QTWEBENGINE_REMOTE_DEBUGGING=9222 ;;
    --all-js)  export CCP4I2_REPORT_DEBUG=1 ;;
    *) echo "Unknown switch $arg (use --no-gpu, --inspect, --all-js)"; exit 1 ;;
  esac
done

mkdir -p "$HOME/ccp4i2-debug"
LOG="$HOME/ccp4i2-debug/session-$(date +%Y%m%d-%H%M%S).log"
{
  echo "CCP4: $CCP4DIR"
  echo "switches: $*"
  echo "QTWEBENGINE_CHROMIUM_FLAGS=$QTWEBENGINE_CHROMIUM_FLAGS QTWEBENGINE_REMOTE_DEBUGGING=$QTWEBENGINE_REMOTE_DEBUGGING"
  uname -a; sw_vers 2>/dev/null
} > "$LOG"
echo "Starting CCP4i2. Output is being saved to $LOG"
[ -n "$QTWEBENGINE_REMOTE_DEBUGGING" ] && echo "Open http://localhost:9222 in Chrome to inspect report pages."
"$CCP4DIR/bin/ccp4i2" >> "$LOG" 2>&1
echo "CCP4i2 has closed. Output: $LOG   Report page errors: $HOME/.CCP4I2/logs/report_view.log"
