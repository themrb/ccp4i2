#!/bin/bash
# Install, check, update or remove the fixed CCP4i2 screens on a Mac or Linux machine.
#
#   bash install-fixes.sh           look, explain, ask, then install
#   bash install-fixes.sh check     only look and report; change nothing
#   bash install-fixes.sh update    fetch the latest fixes into the working copy
#   bash install-fixes.sh undo      put the original CCP4i2 back
#
# What install does: downloads the repository as a git working copy, makes a
# dated copy of the project database, renames the installed ccp4i2 folder to
# ccp4i2-original, and moves the working copy into its place as a real folder
# (CCP4 never runs through a link). ~/ccp4i2-fixes is a shortcut to it: an edit
# made there is live the next time CCP4i2 starts. It then tests that CCP4's own
# Python can load the new copy, and puts the original back if it cannot.
# CCP4i2 is all Python: there is nothing to compile. Nothing in CCP4 is deleted.

# Everything is inside main, called on the last line: bash has to read the whole
# file before any of it runs, so a cut-off download or a line this bash cannot
# read stops the script before it has changed anything.
main() {
REPO_URL="${FIXES_REPO_URL:-https://github.com/themrb/ccp4i2.git}"
# The fixes exist on two branches, chosen below from the installed version:
BRANCH_10="fix-undefined-name-crashes"       # CCP4 10: CCP4i2 2.7.x
BRANCH_9="fixes-for-ccp4-9"                  # CCP4 9:  built on CCP4i2 2.6.3
REPO="${FIXES_DIR:-$HOME/ccp4i2-fixes}"       # shortcut to the working copy (the copy itself, before install and after undo)
MODE="${1:-install}"
DB="${I2_DB:-$HOME/.CCP4I2/db/database.sqlite}"
BACKUPS="${I2_BACKUPS:-$HOME/ccp4i2-fixes-backup}"

say()  { printf '%s\n' "$*"; }
stop() { say ""; say "STOPPED: $*"; say "Nothing more was changed."; exit 1; }

# --- find CCP4 ---------------------------------------------------------------
CCP4DIR=""
for d in "$CCP4_ROOT" "$CCP4"; do
  if [ -n "$d" ] && [ -d "$d/bin" ]; then CCP4DIR="$d"; break; fi
done
if [ -z "$CCP4DIR" ]; then
  FOUND=$(ls -d /Applications/ccp4-* /opt/xtal/ccp4-* "$HOME"/ccp4-* 2>/dev/null | while read d; do [ -d "$d/bin" ] && echo "$d"; done)
  COUNT=$(printf '%s\n' "$FOUND" | grep -c .)
  [ "$COUNT" -ge 1 ] || stop "No CCP4 folder found (looked in /Applications/ccp4-*). If it is somewhere else, put  CCP4_ROOT=/path/to/ccp4  in front of the command."
  if [ "$COUNT" -gt 1 ]; then
    say "More than one CCP4 is installed:"; printf '%s\n' "$FOUND" | sed 's/^/    /'
    stop "Choose the one you use by putting its folder in front of the command, for example:  CCP4_ROOT=$(printf '%s\n' "$FOUND" | tail -1) bash ..."
  fi
  CCP4DIR="$FOUND"
fi

# --- find the installed CCP4i2 (current or already swapped) --------------------
INSTALLED=""
for d in "$CCP4DIR/share/ccp4i2" \
         "$CCP4DIR"/Frameworks/Python.framework/Versions/*/lib/python3.*/site-packages/ccp4i2 \
         "$CCP4DIR"/lib/python3.*/site-packages/ccp4i2 \
         "$CCP4DIR/lib/site-packages/ccp4i2"; do
  if [ -f "$d/VERSION" ] || [ -f "$d-original/VERSION" ]; then INSTALLED="$d"; break; fi
done
[ -n "$INSTALLED" ] || stop "CCP4 is at $CCP4DIR but no ccp4i2 folder was found inside it. Please send this message back."
ORIGINAL="$INSTALLED-original"

HAVE="unknown"
if [ -f "$ORIGINAL/VERSION" ]; then HAVE=$(tr -d ' v\r\n' < "$ORIGINAL/VERSION")
elif [ -f "$INSTALLED/VERSION" ]; then HAVE=$(tr -d ' v\r\n' < "$INSTALLED/VERSION"); fi
case "$HAVE" in
  2.7|2.7.*) BRANCH="$BRANCH_10" ;;
  2.4*|2.5*|2.6*) BRANCH="$BRANCH_9" ;;
  *) BRANCH="" ;;
esac
ZIP_URL="https://github.com/themrb/ccp4i2/archive/refs/heads/$BRANCH.zip"
FIXED="no"
if [ -L "$INSTALLED" ]; then FIXED="yes (older style: through a link to $(readlink "$INSTALLED"))"
elif [ -d "$ORIGINAL" ] && [ -d "$INSTALLED" ]; then FIXED="yes"; fi
# where the working copy is right now
WC="$REPO"; [ "$FIXED" = "yes" ] && WC="$INSTALLED"

# git on a Mac is a stub that opens an install window unless the developer tools are there
havegit() {
  command -v git >/dev/null 2>&1 || return 1
  if [ "$(uname)" = "Darwin" ]; then xcode-select -p >/dev/null 2>&1 || return 1; fi
  return 0
}

# Make or refresh the working copy at $REPO. Never discards edits made there.
fetch() {
  if [ -d "$WC/.git" ]; then
    havegit || { say "Working copy is at $WC (git is not available, so it was not updated)."; return 0; }
    say "Updating the working copy at $WC ..."
    if git -C "$WC" pull --ff-only --quiet; then say "Up to date: $(git -C "$WC" log -1 --format='%h %s')"
    else say "NOTE: the working copy could not be updated automatically (it has its own changes or no connection). It is used as it is."; fi
    return 0
  fi
  if [ -e "$WC" ]; then
    [ -f "$WC/bin/browser.py" ] && { say "Using the existing copy at $WC (not a git working copy, so it was not updated)."; return 0; }
    stop "$WC exists but is not a CCP4i2 copy. Move it away or set FIXES_DIR to another folder."
  fi
  if havegit; then
    say "Downloading the repository to $WC (about 800 MB, this can take some minutes) ..."
    git clone --quiet --depth 1 --branch "$BRANCH" "$REPO_URL" "$WC" || { rm -rf "$WC"; stop "The download failed. Check the internet connection and try again."; }
  else
    say "git is not installed, so a plain copy is downloaded instead (it can be edited, but 'update' will not work)."
    say "To get git on a Mac, run:  xcode-select --install"
    WORK=$(mktemp -d "${TMPDIR:-/tmp}/ccp4i2-fixes.XXXXXX") || stop "Could not make a temporary folder."
    curl -fSL "$ZIP_URL" -o "$WORK/fixes.zip" || stop "The download failed. Check the internet connection and try again."
    unzip -q "$WORK/fixes.zip" -d "$WORK" || stop "The download could not be unpacked."
    mv "$(ls -d "$WORK"/ccp4i2-* | head -1)" "$WC" || stop "Could not move the download to $WC"
    rm -rf "$WORK"
  fi
}

# Can CCP4's own Python load the copy that is now in place? Prints what it finds.
# Returns 1 only when the copy clearly cannot be loaded.
selftest() {
  PY="$CCP4DIR/bin/ccp4-python"
  [ -x "$PY" ] || { say "Self-test: skipped (no ccp4-python in $CCP4DIR/bin)."; return 0; }
  TESTDIR=$(mktemp -d "${TMPDIR:-/tmp}/ccp4i2-selftest.XXXXXX") || { say "Self-test: skipped (no temporary folder)."; return 0; }
  # The test program is written to a file first: old versions of bash (the one on
  # every Mac) cannot hold it inside a command substitution.
  cat > "$TESTDIR/selftest.py" <<'PYEOF'
import sys, os
top = sys.argv[1]
sys.path.insert(0, top)
print('python', sys.version.split()[0])
import gemmi
from utils import fab_domains, refine_checks
bad = 0
for folder in ('core', 'qtgui', 'qtcore', 'dbapi', 'report', 'utils', 'wrappers/coot1', 'wrappers/refmac_i2',
               'wrappers/aimless', 'wrappers/pointless', 'wrappers/split_fab', 'pipelines/prosmart_refmac',
               'pipelines/aimless_pipe', 'pipelines/phaser_pipeline'):
    for where, dirs, files in os.walk(os.path.join(top, folder)):
        for name in files:
            if name.endswith('.py'):
                path = os.path.join(where, name)
                try:
                    compile(open(path, encoding='utf-8', errors='replace').read(), path, 'exec')
                except SyntaxError as e:
                    bad += 1
                    print('does not suit this Python:', path, 'line', e.lineno)
if bad == 0:
    print('REQUIRED-OK')
try:
    from core import CCP4TaskManager
    found = CCP4TaskManager.CTaskManager().searchDefFile('split_fab')
    print('new Fab task:', 'found' if found else 'NOT FOUND in the task list')
except Exception as e:
    print('new Fab task: could not be checked from Terminal (%s); look for "Split an antibody Fab" in the task list' % type(e).__name__)
PYEOF
  if [ -f "$CCP4DIR/bin/ccp4.setup-sh" ]; then . "$CCP4DIR/bin/ccp4.setup-sh" >/dev/null 2>&1; fi
  "$PY" "$TESTDIR/selftest.py" "$INSTALLED" > "$TESTDIR/out.txt" 2>&1
  tail -12 "$TESTDIR/out.txt" | sed 's/^/  self-test: /'
  if grep -q "REQUIRED-OK" "$TESTDIR/out.txt"; then rm -rf "$TESTDIR"; return 0; fi
  rm -rf "$TESTDIR"; return 1
}

# Put the original back; the working copy moves to $REPO and is kept.
restore() {
  [ -d "$ORIGINAL" ] || return 1
  if [ -L "$INSTALLED" ]; then $P rm "$INSTALLED" || return 1
  elif [ -e "$INSTALLED" ]; then
    [ -L "$REPO" ] && rm "$REPO"
    [ -e "$REPO" ] && mv "$REPO" "$REPO-older-$(date +%Y%m%d-%H%M%S)"
    $P mv "$INSTALLED" "$REPO" || return 1
    [ -n "$P" ] && $P chown -R "$(id -un)" "$REPO"
  fi
  $P mv "$ORIGINAL" "$INSTALLED"
}

say "CCP4 folder:          $CCP4DIR"
say "CCP4i2 folder:        $INSTALLED"
say "CCP4i2 version:       $HAVE   (fixes to use: ${BRANCH:-none for this version})"
say "Fixes installed now:  $FIXED"
say "Original kept at:     $( [ -d "$ORIGINAL" ] && echo "$ORIGINAL" || echo "no copy yet" )"
say "Working copy:         $( [ -d "$WC" ] && echo "$WC" || echo "not downloaded yet" )   shortcut: $REPO"
say "git available:        $( havegit && echo yes || echo no )"
say "Project database:     $( [ -f "$DB" ] && echo "$DB" || echo "not found at $DB" )"
say "Can write there:      $( [ -w "$(dirname "$INSTALLED")" ] && echo yes || echo "not without the Mac login password - the installer will ask" )"
COOT=$(ls "$HOME"/coot-build/bin/coot-1 "$CCP4DIR"/bin/coot-1 "$CCP4DIR"/libexec/coot-1 "$CCP4DIR"/coot_py3/bin/coot-1 /opt/homebrew/bin/coot 2>/dev/null | tr '\n' ' ')
say "Coot 1 found at:      ${COOT:-nowhere looked}"
# which version each one is (Coot answers this without opening a window);
# one that does not answer within 20 seconds is stopped
VFILE=$(mktemp 2>/dev/null || echo "${TMPDIR:-/tmp}/coot-version.$$")
for c in $COOT; do
  "$c" --version > "$VFILE" 2>/dev/null &
  P=$!; N=0
  while kill -0 "$P" 2>/dev/null && [ "$N" -lt "${COOT_VERSION_WAIT:-20}" ]; do sleep 1; N=$((N+1)); done
  kill "$P" 2>/dev/null; wait "$P" 2>/dev/null
  V=$(grep -i -m 1 '[0-9]\.[0-9]' "$VFILE" 2>/dev/null | cut -c1-70)
  say "    $c: ${V:-version not given}"
done
rm -f "$VFILE"
say "Computer:             $(uname -sm)"
BASE="$INSTALLED"; [ -d "$ORIGINAL" ] && BASE="$ORIGINAL"
EDITED=$(find "$BASE" -name '*.py' -newer "$BASE/VERSION" 2>/dev/null | head -16)
# a long list means the installer simply gave files different dates: say nothing then
if [ -n "$EDITED" ] && [ "$(printf '%s\n' "$EDITED" | grep -c .)" -le 15 ]; then
  say ""
  say "NOTE: these files in the original CCP4i2 look as if they were changed after CCP4 was installed"
  say "(by hand, or by an assistant). Such changes are not carried into the fixed copy; they stay in ccp4i2-original:"
  printf '%s\n' "$EDITED" | sed 's/^/    /'
fi

[ "$MODE" = "check" ] && { say ""; say "Check only: nothing was changed."; exit 0; }

if [ "$MODE" = "update" ]; then
  [ -d "$WC" ] || stop "There is no working copy yet. Run without 'update' to install."
  fetch; say ""; say "DONE. Restart CCP4i2 to use the updated copy."; exit 0
fi

running() { pgrep -f "ccp4i2/bin/browser.py" >/dev/null 2>&1 || pgrep -f "$INSTALLED/" >/dev/null 2>&1; }
running && stop "CCP4i2 is open, or one of its jobs is still running. Quit CCP4i2 and wait for jobs to finish, then run this again."
# --- permission to change the CCP4 folder ---------------------------------------
# P is put in front of every command that changes the CCP4 folder: empty, or sudo.
PARENT="$(dirname "$INSTALLED")"
P=""
probe() { $P mkdir "$PARENT/.ccp4i2-fixes-probe" 2>/dev/null && $P rmdir "$PARENT/.ccp4i2-fixes-probe" 2>/dev/null; }
blocked_by_macos() {
  say ""
  say "macOS is stopping Terminal from changing the CCP4 folder. To allow it:"
  say "  1. System Settings is being opened at Privacy & Security."
  say "  2. Open 'App Management' (or 'Full Disk Access'), and switch on Terminal."
  say "  3. Quit Terminal completely, open it again, and run the same command."
  [ "$(uname)" = "Darwin" ] && { open "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles" 2>/dev/null || open "x-apple.systempreferences:com.apple.preference.security" 2>/dev/null; }
  stop "Terminal needs permission from macOS first (steps above)."
}
if ! probe; then
  if [ -w "$PARENT" ]; then
    blocked_by_macos
  fi
  say ""
  say "This account cannot change $PARENT directly."
  say "If this Mac lets you install software, type the password you log in to the Mac with"
  say "at the prompt below (nothing shows while you type). It is used only to rename the"
  say "CCP4i2 folder and put the new one in its place."
  command -v sudo >/dev/null 2>&1 && sudo -v || stop "No administrator permission (common on university-managed Macs: ask IT, or use only the stand-alone tools, which need no installing; see FIXES.md)."
  P="sudo"
  probe || blocked_by_macos
fi

# --- undo --------------------------------------------------------------------
if [ "$MODE" = "undo" ]; then
  [ -d "$ORIGINAL" ] || stop "There is no saved original at $ORIGINAL, so there is nothing to undo."
  restore || stop "Could not put the original back. It is still at $ORIGINAL."
  say ""; say "DONE: the original CCP4i2 is back. The working copy, with any edits, is kept at $REPO"
  say "Database copies, if a project needs restoring, are in $BACKUPS"
  exit 0
fi
[ "$MODE" = "install" ] || stop "Unknown word '$MODE'. Use: check, update, undo, or nothing."

# --- install -----------------------------------------------------------------
[ -n "$BRANCH" ] || stop "This CCP4i2 is version $HAVE. The fixes exist for 2.4 to 2.7 only, so nothing is installed. Please send the lines above back."
case "$HAVE" in
  2.7*|2.6.3*) ;;
  *) say ""; say "NOTE: this CCP4i2 ($HAVE) is older than the 2.6.3 the fixes for CCP4 9 are built on."
     say "It is safer to update CCP4 first (CCP4 Update Manager) and run this again. You can still go on:"
     say "the self-test at the end puts the original back if the new copy cannot be loaded." ;;
esac
if [ -f "$WC/VERSION" ]; then
  WCV=$(tr -d ' v\r\n' < "$WC/VERSION")
  case "$HAVE/$WCV" in 2.7*/2.7*|2.[456]*/2.6*) ;; *) [ "$FIXED" = "yes" ] || stop "The working copy at $WC is for CCP4i2 $WCV but this CCP4 has $HAVE (was CCP4 upgraded?). Rename or remove $WC and run this again to download the right one." ;; esac
fi
FREE=$(df -k "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')
[ -n "$FREE" ] && [ "$FREE" -lt 2500000 ] && stop "Less than 2.5 GB is free on the disk; the download and the kept original need about 2 GB."

say ""
say "This will: download the repository (about 800 MB), copy the project database to"
say "$BACKUPS, rename the CCP4i2 folder to ccp4i2-original, and put the"
say "downloaded copy in its place, with a shortcut at $REPO."
say "'bash install-fixes.sh undo' reverses it."
printf "Type yes to go ahead: "
{ read ANSWER < /dev/tty; } 2>/dev/null || read ANSWER
[ "$ANSWER" = "yes" ] || stop "You did not type yes."

fetch
[ -f "$WC/VERSION" ] && [ -f "$WC/bin/browser.py" ] && [ -f "$WC/utils/fab_domains.py" ] || stop "The working copy at $WC looks incomplete, so nothing was installed."

mkdir -p "$BACKUPS" || stop "Could not make $BACKUPS"
if [ -f "$DB" ]; then
  cp -p "$DB" "$BACKUPS/database-$(date +%Y%m%d-%H%M%S).sqlite" || stop "Could not copy the project database, so nothing was installed."
  say "Database copied to $BACKUPS"
fi

if [ "$FIXED" != "yes" ]; then
  if [ -L "$INSTALLED" ]; then
    $P rm "$INSTALLED" || stop "Could not replace the existing link."
  elif [ -d "$ORIGINAL" ]; then
    stop "Both $INSTALLED and $ORIGINAL exist but the fixes do not look installed. Please send this message back."
  else
    $P mv "$INSTALLED" "$ORIGINAL" || stop "Could not rename the installed CCP4i2 folder."
  fi
  say "Moving the working copy into place ..."
  if ! $P mv "$REPO" "$INSTALLED"; then
    [ -e "$INSTALLED" ] || $P mv "$ORIGINAL" "$INSTALLED"
    stop "Could not move the working copy into place; the original was put back."
  fi
  # the working copy stays owned by this account, so it can be edited and updated without a password
  [ -n "$P" ] && $P chown -R "$(id -un)" "$INSTALLED"
  ln -s "$INSTALLED" "$REPO" || say "NOTE: could not make the shortcut at $REPO; the working copy is at $INSTALLED"
fi

if ! selftest; then
  restore && stop "CCP4's Python could not load the new copy (lines above), so the ORIGINAL WAS PUT BACK. The working copy is kept at $REPO. Please send the lines above back."
  stop "CCP4's Python could not load the new copy AND the original could not be put back automatically. The original is at $ORIGINAL: rename it back to ccp4i2."
fi

say ""
say "DONE: the fixed CCP4i2 is installed. Start CCP4i2 as usual."
say "Try it on a copy of a project first."
say "  Edit the code:      in $REPO (restart CCP4i2 to see a change)"
say "  Get newer fixes:    bash $REPO/bin/install-fixes.sh update"
say "  Go back:            bash $REPO/bin/install-fixes.sh undo"
say "  What changed and how to use it:   $REPO/FIXES.md"
say "Before updating CCP4 itself, run the 'undo' line first, then install again afterwards:"
say "a CCP4 update replaces files in this folder."

# Second part, separate from the first: a newer Coot. Whatever happens in it,
# the CCP4i2 fixes above are installed and stay installed.
if [ "$(uname -s)" = Darwin ] && [ -f "$REPO/bin/build-coot.sh" ] && [ -z "$FIXES_SKIP_COOT" ]; then
  say ""
  say "------------------------------------------------------------------"
  say "Second part: a newer Coot 1 (you are asked before anything is done)"
  say "------------------------------------------------------------------"
  bash "$REPO/bin/build-coot.sh" || {
    say ""
    say "The newer Coot was not set up (see above). The CCP4i2 fixes ARE installed"
    say "and work with the Coot you already have. To try the Coot part again:"
    say "    bash $REPO/bin/build-coot.sh"
  }
fi
}

main "$@"
