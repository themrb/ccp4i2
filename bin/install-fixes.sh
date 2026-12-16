#!/bin/bash
# Install, check, update or remove the fixed CCP4i2 screens on a Mac or Linux machine.
#
#   bash install-fixes.sh           look, explain, ask, then install
#   bash install-fixes.sh check     only look and report; change nothing
#   bash install-fixes.sh update    fetch the latest fixes into the working copy
#   bash install-fixes.sh undo      put the original CCP4i2 back
#
# What install does: downloads the repository to a folder in the home directory
# (~/ccp4i2-fixes, a git working copy), makes a dated copy of the project
# database, renames the installed ccp4i2 folder to ccp4i2-original, and puts a
# link to the working copy in its place. CCP4i2 then runs straight from the
# working copy, so an edit there is live the next time CCP4i2 starts. CCP4i2 is
# all Python: there is nothing to compile. Nothing in CCP4 is deleted.

BRANCH="fix-undefined-name-crashes"
REPO_URL="${FIXES_REPO_URL:-https://github.com/themrb/ccp4i2.git}"
ZIP_URL="https://github.com/themrb/ccp4i2/archive/refs/heads/$BRANCH.zip"
REPO="${FIXES_DIR:-$HOME/ccp4i2-fixes}"       # the working copy CCP4i2 will run from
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
FIXED="no"; [ -L "$INSTALLED" ] && FIXED="yes, running from $(readlink "$INSTALLED")"

# git on a Mac is a stub that opens an install window unless the developer tools are there
havegit() {
  command -v git >/dev/null 2>&1 || return 1
  if [ "$(uname)" = "Darwin" ]; then xcode-select -p >/dev/null 2>&1 || return 1; fi
  return 0
}

# Make or refresh the working copy at $REPO. Never discards edits made there.
fetch() {
  if [ -d "$REPO/.git" ]; then
    havegit || { say "Working copy is at $REPO (git is not available, so it was not updated)."; return 0; }
    say "Updating the working copy at $REPO ..."
    if git -C "$REPO" pull --ff-only --quiet; then say "Up to date: $(git -C "$REPO" log -1 --format='%h %s')"
    else say "NOTE: the working copy could not be updated automatically (it has its own changes or no connection). It is used as it is."; fi
    return 0
  fi
  if [ -e "$REPO" ]; then
    [ -f "$REPO/bin/browser.py" ] && { say "Using the existing copy at $REPO (not a git working copy, so it was not updated)."; return 0; }
    stop "$REPO exists but is not a CCP4i2 copy. Move it away or set FIXES_DIR to another folder."
  fi
  if havegit; then
    say "Downloading the repository to $REPO (about 800 MB, this can take some minutes) ..."
    git clone --quiet --depth 1 --branch "$BRANCH" "$REPO_URL" "$REPO" || { rm -rf "$REPO"; stop "The download failed. Check the internet connection and try again."; }
  else
    say "git is not installed, so a plain copy is downloaded instead (it can be edited, but 'update' will not work)."
    say "To get git on a Mac, run:  xcode-select --install"
    WORK=$(mktemp -d "${TMPDIR:-/tmp}/ccp4i2-fixes.XXXXXX") || stop "Could not make a temporary folder."
    curl -fSL "$ZIP_URL" -o "$WORK/fixes.zip" || stop "The download failed. Check the internet connection and try again."
    unzip -q "$WORK/fixes.zip" -d "$WORK" || stop "The download could not be unpacked."
    mv "$(ls -d "$WORK"/ccp4i2-* | head -1)" "$REPO" || stop "Could not move the download to $REPO"
    rm -rf "$WORK"
  fi
}

say "CCP4 folder:          $CCP4DIR"
say "CCP4i2 folder:        $INSTALLED"
say "CCP4i2 version:       $HAVE   (the fixes are built on $WANT.x)"
say "Fixes installed now:  $FIXED"
say "Original kept at:     $( [ -d "$ORIGINAL" ] && echo "$ORIGINAL" || echo "(no copy yet)" )"
say "Working copy:         $( [ -d "$REPO" ] && echo "$REPO" || echo "(not downloaded yet; will be $REPO)" )"
say "git available:        $( havegit && echo yes || echo no )"
say "Project database:     $( [ -f "$DB" ] && echo "$DB" || echo "not found at $DB" )"
say "Can write there:      $( [ -w "$(dirname "$INSTALLED")" ] && echo yes || echo NO )"
COOT=$(ls "$CCP4DIR"/bin/coot-1 "$CCP4DIR"/libexec/coot-1 "$CCP4DIR"/coot_py3/bin/coot-1 /opt/homebrew/bin/coot 2>/dev/null | tr '\n' ' ')
say "Coot 1 found at:      ${COOT:-nowhere looked}"
say "Computer:             $(uname -sm)"

[ "$MODE" = "check" ] && { say ""; say "Check only: nothing was changed."; exit 0; }

if [ "$MODE" = "update" ]; then
  [ -d "$REPO" ] || stop "There is no working copy at $REPO yet. Run without 'update' to install."
  fetch; say ""; say "DONE. Restart CCP4i2 to use the updated copy."; exit 0
fi

running() { pgrep -f "ccp4i2/bin/browser.py" >/dev/null 2>&1; }
running && stop "CCP4i2 is open. Quit it, then run this again."
[ -w "$(dirname "$INSTALLED")" ] || stop "This account cannot change $(dirname "$INSTALLED") (common on university-managed Macs). The stand-alone tools still work without installing; see the notes."

# --- undo --------------------------------------------------------------------
if [ "$MODE" = "undo" ]; then
  [ -d "$ORIGINAL" ] || stop "There is no saved original at $ORIGINAL, so there is nothing to undo."
  if [ -L "$INSTALLED" ]; then rm "$INSTALLED" || stop "Could not remove the link at $INSTALLED"
  elif [ -e "$INSTALLED" ]; then mv "$INSTALLED" "$INSTALLED-removed-$(date +%Y%m%d-%H%M%S)" || stop "Could not move the current copy aside."; fi
  mv "$ORIGINAL" "$INSTALLED" || stop "Could not put the original back. It is still at $ORIGINAL."
  say ""; say "DONE: the original CCP4i2 is back. The working copy at $REPO is untouched."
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
say "This will: download the repository to $REPO, copy the project database to"
say "$BACKUPS, rename the CCP4i2 folder to ccp4i2-original, and put a link to"
say "$REPO in its place. 'bash install-fixes.sh undo' reverses it."
printf "Type yes to go ahead: "
{ read ANSWER < /dev/tty; } 2>/dev/null || read ANSWER
[ "$ANSWER" = "yes" ] || stop "You did not type yes."

fetch
[ -f "$REPO/VERSION" ] && [ -f "$REPO/bin/browser.py" ] && [ -f "$REPO/utils/fab_domains.py" ] || stop "The working copy at $REPO looks incomplete, so nothing was installed."

mkdir -p "$BACKUPS" || stop "Could not make $BACKUPS"
if [ -f "$DB" ]; then
  cp -p "$DB" "$BACKUPS/database-$(date +%Y%m%d-%H%M%S).sqlite" || stop "Could not copy the project database, so nothing was installed."
  say "Database copied to $BACKUPS"
fi

if [ -L "$INSTALLED" ]; then
  rm "$INSTALLED" || stop "Could not replace the existing link."
elif [ -d "$ORIGINAL" ]; then
  stop "Both $INSTALLED and $ORIGINAL exist as real folders. Please send this message back."
else
  mv "$INSTALLED" "$ORIGINAL" || stop "Could not rename the installed CCP4i2 folder."
fi
if ! ln -s "$REPO" "$INSTALLED"; then
  mv "$ORIGINAL" "$INSTALLED"
  stop "Could not make the link; the original was put back."
fi

say ""
say "DONE: CCP4i2 now runs from $REPO. Start CCP4i2 as usual."
say "Try it on a copy of a project first."
say "  Edit the code:      in $REPO (restart CCP4i2 to see a change)"
say "  Get newer fixes:    bash $REPO/bin/install-fixes.sh update"
say "  Go back:            bash $REPO/bin/install-fixes.sh undo"
