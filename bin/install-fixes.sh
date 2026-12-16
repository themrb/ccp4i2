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

BRANCH="fix-undefined-name-crashes"
REPO_URL="${FIXES_REPO_URL:-https://github.com/themrb/ccp4i2.git}"
ZIP_URL="https://github.com/themrb/ccp4i2/archive/refs/heads/$BRANCH.zip"
REPO="${FIXES_DIR:-$HOME/ccp4i2-fixes}"       # shortcut to the working copy (the copy itself, before install and after undo)
WANT="2.7"                                   # the fixes are built on CCP4i2 2.7.x
MODE="${1:-install}"
DB="${I2_DB:-$HOME/.CCP4I2/db/database.sqlite}"
BACKUPS="${I2_BACKUPS:-$HOME/ccp4i2-fixes-backup}"

say()  { printf '%s\n' "$*"; }
stop() { say ""; say "STOPPED: $*"; say "Nothing more was changed."; exit 1; }

# --- find CCP4 ---------------------------------------------------------------
CCP4DIR=""
for d in "$CCP4_ROOT" "$CCP4" $(ls -d /Applications/ccp4-* /opt/xtal/ccp4-* "$HOME"/ccp4-* 2>/dev/null | sort -r); do
  if [ -n "$d" ] && [ -d "$d/bin" ]; then CCP4DIR="$d"; break; fi
done
[ -n "$CCP4DIR" ] || stop "No CCP4 folder found (looked in /Applications/ccp4-*). If it is somewhere else, run:  CCP4_ROOT=/path/to/ccp4 bash install-fixes.sh"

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
  OUT=$( ( [ -f "$CCP4DIR/bin/ccp4.setup-sh" ] && . "$CCP4DIR/bin/ccp4.setup-sh" >/dev/null 2>&1
           cd "$INSTALLED" && "$PY" - "$INSTALLED" <<'PYEOF'
import sys, os
top = sys.argv[1]
sys.path.insert(0, top)
import gemmi
from utils import fab_domains, refine_checks
from core import CCP4Utils, CCP4TaskManager
print('loaded from', os.path.dirname(os.path.dirname(os.path.abspath(CCP4Utils.__file__))))
print('REQUIRED-OK')
try:
    found = CCP4TaskManager.CTaskManager().searchDefFile('split_fab')
    print('new Fab task:', 'found' if found else 'NOT FOUND in the task list')
except Exception as e:
    print('new Fab task: could not be checked here (%s)' % type(e).__name__)
PYEOF
         ) 2>&1 )
  say "$OUT" | tail -12 | sed 's/^/  self-test: /'
  case "$OUT" in *REQUIRED-OK*) return 0 ;; *) return 1 ;; esac
}

# Put the original back; the working copy moves to $REPO and is kept.
restore() {
  [ -d "$ORIGINAL" ] || return 1
  if [ -L "$INSTALLED" ]; then rm "$INSTALLED" || return 1
  elif [ -e "$INSTALLED" ]; then
    [ -L "$REPO" ] && rm "$REPO"
    [ -e "$REPO" ] && mv "$REPO" "$REPO-older-$(date +%Y%m%d-%H%M%S)"
    mv "$INSTALLED" "$REPO" || return 1
  fi
  mv "$ORIGINAL" "$INSTALLED"
}

say "CCP4 folder:          $CCP4DIR"
say "CCP4i2 folder:        $INSTALLED"
say "CCP4i2 version:       $HAVE   (the fixes are built on $WANT.x)"
say "Fixes installed now:  $FIXED"
say "Original kept at:     $( [ -d "$ORIGINAL" ] && echo "$ORIGINAL" || echo "(no copy yet)" )"
say "Working copy:         $( [ -d "$WC" ] && echo "$WC" || echo "(not downloaded yet)" )   shortcut: $REPO"
say "git available:        $( havegit && echo yes || echo no )"
say "Project database:     $( [ -f "$DB" ] && echo "$DB" || echo "not found at $DB" )"
say "Can write there:      $( [ -w "$(dirname "$INSTALLED")" ] && echo yes || echo NO )"
COOT=$(ls "$CCP4DIR"/bin/coot-1 "$CCP4DIR"/libexec/coot-1 "$CCP4DIR"/coot_py3/bin/coot-1 /opt/homebrew/bin/coot 2>/dev/null | tr '\n' ' ')
say "Coot 1 found at:      ${COOT:-nowhere looked}"
say "Computer:             $(uname -sm)"

[ "$MODE" = "check" ] && { say ""; say "Check only: nothing was changed."; exit 0; }

if [ "$MODE" = "update" ]; then
  [ -d "$WC" ] || stop "There is no working copy yet. Run without 'update' to install."
  fetch; say ""; say "DONE. Restart CCP4i2 to use the updated copy."; exit 0
fi

running() { pgrep -f "ccp4i2/bin/browser.py" >/dev/null 2>&1; }
running && stop "CCP4i2 is open. Quit it, then run this again."
[ -w "$(dirname "$INSTALLED")" ] || stop "This account cannot change $(dirname "$INSTALLED") (common on university-managed Macs). The stand-alone tools still work without installing; see the notes."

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
case "$HAVE" in
  $WANT|$WANT.*) ;;
  *) stop "This CCP4i2 is version $HAVE and the fixes are built on $WANT.x, so they are not installed. Please send the lines above back." ;;
esac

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
    rm "$INSTALLED" || stop "Could not replace the existing link."
  elif [ -d "$ORIGINAL" ]; then
    stop "Both $INSTALLED and $ORIGINAL exist but the fixes do not look installed. Please send this message back."
  else
    mv "$INSTALLED" "$ORIGINAL" || stop "Could not rename the installed CCP4i2 folder."
  fi
  say "Moving the working copy into place ..."
  if ! mv "$REPO" "$INSTALLED"; then
    [ -e "$INSTALLED" ] || mv "$ORIGINAL" "$INSTALLED"
    stop "Could not move the working copy into place; the original was put back."
  fi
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
