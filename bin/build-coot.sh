#!/bin/bash
# Build the current Coot 1 from source on a Mac, into your home folder, for the
# CCP4i2 "Coot 1" task to use in place of the older Coot that CCP4 ships.
#
#   bash ~/ccp4i2-fixes/bin/build-coot.sh           walks through it, asking before each step
#   bash ~/ccp4i2-fixes/bin/build-coot.sh check     look only, change nothing
#   bash ~/ccp4i2-fixes/bin/build-coot.sh rebuild   after editing ~/coot-src
#   bash ~/ccp4i2-fixes/bin/build-coot.sh undo      CCP4i2 goes back to CCP4's Coot
#
# Homebrew supplies the libraries Coot needs (and nothing else: Coot itself is
# compiled here from ~/coot-src, which is a git working copy you can edit).
# The steps follow Homebrew's own recipe for Coot ("brew cat brewsci/bio/coot");
# when a step here fails after a Coot or Homebrew update, that recipe is the
# reference to compare with.
#
# Nothing in CCP4 is changed. The built Coot is in ~/coot-build; the Coot 1
# task uses ~/coot-build/bin/coot-1 when it is there, and CCP4's Coot when not.
#
# Written on Linux from the recipe; not yet run on a Mac.

main() {

MODE="${1:-build}"
SRC="${COOT_SRC:-$HOME/coot-src}"
PREFIX="${COOT_PREFIX:-$HOME/coot-build}"
LAUNCHER="$PREFIX/bin/coot-1"
LOGDIR="$PREFIX/logs"
REPO="${COOT_REPO_URL:-https://github.com/pemsley/coot.git}"
FORMULA="brewsci/bio/coot"

say()  { printf '%s\n' "$*"; }
stop() { printf '\nStopped: %s\n' "$*" >&2; exit 1; }

case "$MODE" in
  build|check|rebuild|undo) ;;
  *) stop "unknown word '$MODE' (use: build, check, rebuild or undo)";;
esac

if [ "$MODE" = undo ]; then
  if [ -e "$LAUNCHER" ]; then
    mv "$LAUNCHER" "$LAUNCHER.off" || stop "could not rename $LAUNCHER"
    say "Done. The Coot 1 task will use CCP4's Coot again from the next job."
    say "The build is kept in $PREFIX; 'rebuild' switches it back on."
  else
    say "Nothing to undo: $LAUNCHER is not there, so CCP4i2 is already using CCP4's Coot."
  fi
  exit 0
fi

[ "$(uname -s)" = Darwin ] || [ -n "$COOT_BUILD_ANY_OS" ] || stop "this script is for macOS."

# --- what is here -----------------------------------------------------------
ARCH="$(uname -m)"
ask() {   # ask "question" -> true for yes
  printf '%s [y/N] ' "$1"
  { read ANSWER < /dev/tty; } 2>/dev/null || read ANSWER || ANSWER=n
  case "$ANSWER" in y|Y|yes|YES|Yes) return 0;; *) return 1;; esac
}
pause() { printf '%s' "$1"; { read ANSWER < /dev/tty; } 2>/dev/null || read ANSWER || true; }
look() {
  BREW="$(command -v brew || true)"
  [ -n "$BREW" ] || for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$b" ] && BREW="$b" && break
  done
  HAVE_CLT=yes
  xcode-select -p >/dev/null 2>&1 || HAVE_CLT=no
  FREE_GB="$(df -g "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"
  LOW_SPACE=no
  [ -n "$FREE_GB" ] && [ "$FREE_GB" -lt 15 ] 2>/dev/null && LOW_SPACE=yes
}
look
BUILT=""
[ -x "$LAUNCHER" ] && BUILT="$("$LAUNCHER" --version 2>/dev/null | head -n 1)"

say "Newer Coot: looking at this Mac"
say "  processor:                   $ARCH"
say "  Apple command line tools:    $HAVE_CLT"
say "  Homebrew:                    ${BREW:-not installed}"
say "  free space in home (GB):     ${FREE_GB:-unknown}"
say "  Coot source folder:          $SRC $([ -d "$SRC/.git" ] && echo '(present)' || echo '(not yet)')"
say "  Coot built here:             $([ -x "$LAUNCHER" ] && echo "$LAUNCHER ${BUILT:+($BUILT)}" || echo 'not yet')"

if [ "$MODE" = check ]; then
  say ""
  [ "$HAVE_CLT" = no ] && say "Needed first: Apple's command line tools (the compiler)."
  [ -z "$BREW" ]       && say "Needed first: Homebrew, which supplies the libraries Coot is built on."
  [ "$LOW_SPACE" = yes ] && say "Needed first: at least 15 GB of free space."
  [ "$ARCH" != arm64 ] && say "Note: an Intel Mac. Homebrew would compile Coot's libraries itself here, which takes hours."
  say "Check finished. Nothing was changed. Without 'check' this script walks through each step."
  exit 0
fi

if [ "$MODE" = build ] && [ -x "$LAUNCHER" ] && [ -z "$COOT_BUILD_AGAIN" ]; then
  say ""
  say "A Coot built here is already switched on, so there is nothing to do."
  say "After editing $SRC:  bash $0 rebuild"
  exit 0
fi

if [ "$MODE" = build ]; then
  say ""
  say "CCP4 ships an older Coot 1. The current release fixes several problems on"
  say "the Mac (a hang on first use after logging in on macOS Tahoe, a file window"
  say "that takes minutes to list files, dragging that does not work in rigid body"
  say "fit). This builds the current Coot in your home folder and has CCP4i2 use"
  say "it. CCP4 itself is not changed, and one command switches back."
  say ""
  say "It takes three things, and you are asked before each one:"
  say "  1. Apple's command line tools (the compiler)      $([ "$HAVE_CLT" = yes ] && echo 'already here' || echo 'to install')"
  say "  2. Homebrew, for the libraries Coot is built on   $([ -n "$BREW" ] && echo 'already here' || echo 'to install')"
  say "  3. Downloading the libraries and compiling Coot   several GB; a good part of an hour"
  if [ "$ARCH" != arm64 ]; then
    say ""
    say "This is an Intel Mac. Homebrew has ready-made Coot libraries for Apple Silicon"
    say "only, so step 3 would compile every library here and take several hours."
  fi
  say ""
  ask "Build the newer Coot now?" || { say "Skipped. Nothing was changed. To do it later:  bash $0"; exit 0; }

  [ "$LOW_SPACE" = yes ] && stop "less than 15 GB is free. Free some space, then run:  bash $0"

  # 1. the compiler
  while [ "$HAVE_CLT" = no ]; do
    say ""
    say "Step 1: Apple's command line tools."
    say "A window from Apple will open; click Install there and wait for it to finish"
    say "(it can take 10 minutes or more)."
    ask "Open that window now?" || { say "Stopped here. Nothing else was changed. To continue later:  bash $0"; exit 0; }
    xcode-select --install >/dev/null 2>&1 || true
    pause "Press Return here when Apple's installer says it has finished... "
    look
    [ "$HAVE_CLT" = no ] && say "The command line tools are still not found."
  done

  # 2. Homebrew
  while [ -z "$BREW" ]; do
    say ""
    say "Step 2: Homebrew (https://brew.sh)."
    say "Its own installer will run here. It asks for your Mac password (nothing"
    say "shows as you type it) and to press Return once. It installs into"
    say "$([ "$ARCH" = arm64 ] && echo /opt/homebrew || echo /usr/local) and changes nothing in CCP4."
    ask "Run Homebrew's installer now?" || { say "Stopped here. To continue later:  bash $0"; exit 0; }
    HBSCRIPT="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
      || { say "Could not download Homebrew's installer (is the network up?)."; HBSCRIPT=""; }
    if [ -n "$HBSCRIPT" ]; then
      if ( : < /dev/tty ) 2>/dev/null; then /bin/bash -c "$HBSCRIPT" < /dev/tty; else /bin/bash -c "$HBSCRIPT"; fi \
        || say "Homebrew's installer reported a problem (its own messages are above)."
    fi
    look
    [ -z "$BREW" ] && say "Homebrew is still not found."
  done
  say ""
  say "Step 3: the libraries, the Coot source and the compile. No more questions"
  say "from here; you can leave it running. Each part is named as it starts."
else
  # rebuild: nothing is installed for you; say what is missing and stop
  [ "$HAVE_CLT" = yes ] || stop "Apple's command line tools are missing. Run 'bash $0' to be walked through it."
  [ -n "$BREW" ]        || stop "Homebrew is missing. Run 'bash $0' to be walked through it."
fi

mkdir -p "$LOGDIR" || stop "cannot create $LOGDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$LOGDIR/build-$STAMP.log"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

# run a step, keeping its output in the log; on failure show the end of it
step() {
  local title="$1" pid started waited=0; shift
  say "- $title"
  { echo; echo "===== $title"; echo "+ $*"; } >> "$LOG"
  started=$(date +%s)
  "$@" >> "$LOG" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep "${COOT_TICK:-5}"
    waited=$(( $(date +%s) - started ))
    # a sign of life every two minutes on the long steps
    if [ "$waited" -ge "${COOT_QUIET:-120}" ] && kill -0 "$pid" 2>/dev/null; then
      started=$(date +%s)
      say "    still going: $(tail -n 1 "$LOG" | cut -c1-90)"
    fi
  done
  if ! wait "$pid"; then
    say ""
    say "That step failed. The last lines of its output:"
    tail -n 25 "$LOG" | sed 's/^/    /'
    say ""
    say "Full output: $LOG"
    say "Nothing in CCP4 was changed, and CCP4i2 keeps using the Coot it used before."
    say "Homebrew's own recipe, to compare this script's steps with:  brew cat $FORMULA"
    exit 1
  fi
}

if [ "$MODE" = build ]; then
  step "Homebrew: add the crystallography tap" "$BREW" tap brewsci/bio
  DEPS="$("$BREW" deps --include-build "$FORMULA" 2>>"$LOG")"
  [ -n "$DEPS" ] || stop "Homebrew gave no list of libraries for Coot (brew deps $FORMULA). Log: $LOG"
  # shellcheck disable=SC2086
  step "Homebrew: install the libraries Coot needs (not Coot itself)" "$BREW" install $DEPS
fi

HB="$("$BREW" --prefix)"
opt() { "$BREW" --prefix "$1" 2>/dev/null; }

# --- which Coot release, which Python: taken from Homebrew's recipe ----------
RECIPE="$LOGDIR/recipe-$STAMP.rb"
"$BREW" cat "$FORMULA" > "$RECIPE" 2>>"$LOG" || stop "could not read Homebrew's recipe for Coot (brew cat $FORMULA)."
VERSION="$(sed -n 's|.*refs/tags/Release-\([0-9.]*\)\.tar\.gz.*|\1|p' "$RECIPE" | head -n 1)"
PYFORMULA="$(sed -n 's|.*depends_on "\(python@[0-9.]*\)".*|\1|p' "$RECIPE" | head -n 1)"
[ -n "$PYFORMULA" ] || stop "could not tell which Python Homebrew's Coot recipe uses."
PYVER="${PYFORMULA#python@}"
PYTHON="$(opt "$PYFORMULA")/bin/python$PYVER"
[ -x "$PYTHON" ] || stop "Homebrew's Python is not at $PYTHON (were the libraries installed?)."
BOOSTPY="$(ls "$(opt boost-python3)"/lib/libboost_python3*.dylib 2>/dev/null | sed 's|.*/lib\(boost_python3[0-9]*\)\.dylib|\1|' | grep -v '\.' | head -n 1)"
[ -n "$BOOSTPY" ] || stop "could not find Homebrew's boost-python library."
say "  Coot release in Homebrew's recipe: ${VERSION:-unknown}; Python $PYVER; $BOOSTPY"

# --- the source: a git working copy -----------------------------------------
if [ ! -d "$SRC/.git" ]; then
  [ -e "$SRC" ] && stop "$SRC exists but is not a git working copy; move it away first."
  if [ -n "$VERSION" ] && [ -z "$COOT_BRANCH" ]; then
    step "Fetch the Coot $VERSION source into $SRC" \
         git clone --branch "Release-$VERSION" "$REPO" "$SRC"
  else
    step "Fetch the Coot source (${COOT_BRANCH:-main}) into $SRC" \
         git clone --branch "${COOT_BRANCH:-main}" "$REPO" "$SRC"
  fi
else
  say "- Using the source already in $SRC ($(git -C "$SRC" describe --tags --always 2>/dev/null)); it is not updated or reset"
fi

# --- build settings (what Homebrew sets up for its own builds) ---------------
SHIMS="$PREFIX/shims"
mkdir -p "$SHIMS" "$PREFIX/bin"
# Coot's autogen.sh calls libtoolize; on a Mac Homebrew's is called glibtoolize
[ -x "$HB/bin/glibtoolize" ] && ln -sf "$HB/bin/glibtoolize" "$SHIMS/libtoolize"
[ -x "$HB/bin/glibtool" ]    && ln -sf "$HB/bin/glibtool"    "$SHIMS/libtool"
export PATH="$SHIMS:$(dirname "$PYTHON"):$HB/bin:$PATH"

PKG="$HB/lib/pkgconfig:$HB/share/pkgconfig"
INC="-I$HB/include"
LIB="-L$HB/lib"
for dep in $("$BREW" deps "$FORMULA" 2>/dev/null); do
  d="$HB/opt/${dep##*/}"
  [ -d "$d/lib/pkgconfig" ]   && PKG="$PKG:$d/lib/pkgconfig"
  [ -d "$d/share/pkgconfig" ] && PKG="$PKG:$d/share/pkgconfig"
done
# libraries Homebrew keeps out of its shared folders need naming one by one
for dep in $(sed -n 's|.*depends_on "\([^"]*\)".*|\1|p' "$RECIPE"); do
  d="$HB/opt/${dep##*/}"
  [ -d "$d/include" ] && INC="$INC -I$d/include"
  [ -d "$d/lib" ]     && LIB="$LIB -L$d/lib"
done
export PKG_CONFIG_PATH="$PKG${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"

# RDKit has shipped without one header Coot's build needs; fetch the matching one
RDKIT="$(opt rdkit)"
if [ -n "$RDKIT" ] && ! find -L "$RDKIT/include" -name BoundsMatrixBuilderDetails.h 2>/dev/null | grep -q .; then
  RDVER="$("$BREW" list --versions rdkit | awk '{print $2}' | sed 's/_[0-9]*$//; s/\./_/g')"
  RDINC="$PREFIX/rdkit-include"
  mkdir -p "$RDINC/GraphMol/DistGeomHelpers"
  if [ ! -s "$RDINC/BoundsMatrixBuilderDetails.h" ]; then
    step "Fetch a header missing from Homebrew's RDKit" \
         curl -fsSL -o "$RDINC/BoundsMatrixBuilderDetails.h" \
         "https://raw.githubusercontent.com/rdkit/rdkit/Release_$RDVER/Code/GraphMol/DistGeomHelpers/BoundsMatrixBuilderDetails.h"
  fi
  cp "$RDINC/BoundsMatrixBuilderDetails.h" "$RDINC/GraphMol/DistGeomHelpers/"
  INC="$INC -I$RDINC"
fi
export CPPFLAGS="$INC${CPPFLAGS:+ $CPPFLAGS}"
export LDFLAGS="$LIB${LDFLAGS:+ $LDFLAGS}"
PYSITE="lib/python$PYVER/site-packages"
export PYTHONPATH="$PREFIX/libexec/$PYSITE:$PREFIX/$PYSITE:$(opt numpy)/$PYSITE"

cd "$SRC" || stop "cannot enter $SRC"

if [ "$MODE" = build ] || [ ! -f Makefile ]; then
  step "Prepare the build (autogen)" bash ./autogen.sh
  # the same two corrections Homebrew makes to the generated configure script
  step "Adjust configure for macOS linking" \
       sed -i.orig -e 's/\$wl-flat_namespace//g' \
                   -e 's/\$wl-undefined \${wl}suppress/-undefined dynamic_lookup/g' configure
  step "Configure" ./configure \
       --prefix="$PREFIX" \
       --with-boost="$(opt boost)" \
       --with-boost-libdir="$(opt boost)/lib" \
       --with-gemmi="$(opt gemmi)" \
       --with-glm="$(opt glm)" \
       --with-rdkit-prefix="$RDKIT" \
       --with-fftw-prefix="$(opt clipper4coot)/fftw2" \
       --with-backward --with-libdw --with-netcdf --with-sound --with-vte \
       BOOST_PYTHON_LIB="$BOOSTPY" \
       PYTHON="$PYTHON" \
       SHELL=/bin/bash \
       COOT_BUILD_INFO_STRING="Built from $SRC by build-coot.sh"
fi

step "Compile (the long step; progress is in $LOG)" make -j "$JOBS"
step "Install into $PREFIX" make install

# --- data Coot expects beside itself -----------------------------------------
# name, folder under share/coot: both are "resource" blocks in Homebrew's recipe
fetch_resource() {
  local name="$1" dest="$PREFIX/share/coot/$2" url sum tmp
  [ -n "$(ls -A "$dest" 2>/dev/null)" ] && return 0
  url="$(awk -v n="$name" '$1=="resource" && index($0,"\"" n "\"") {on=1} on && $1=="url" {gsub(/"/,"",$2); print $2; exit}' "$RECIPE")"
  sum="$(awk -v n="$name" '$1=="resource" && index($0,"\"" n "\"") {on=1} on && $1=="sha256" {gsub(/"/,"",$2); print $2; exit}' "$RECIPE")"
  [ -n "$url" ] || { say "  (no '$name' entry in Homebrew's recipe; skipped)"; return 0; }
  tmp="$PREFIX/download-$name"
  rm -rf "$tmp"; mkdir -p "$tmp/x" "$dest" || return 1
  curl -fsSL -o "$tmp/file.tar.gz" "$url" || return 1
  if [ -n "$sum" ] && [ "$(shasum -a 256 "$tmp/file.tar.gz" | awk '{print $1}')" != "$sum" ]; then
    echo "checksum of $url does not match Homebrew's recipe" ; return 1
  fi
  tar -xzf "$tmp/file.tar.gz" -C "$tmp/x" || return 1
  # one top folder inside the archive: take its contents (as Homebrew does)
  if [ "$(ls -A "$tmp/x" | wc -l | tr -d ' ')" = 1 ] && [ -d "$tmp/x/$(ls -A "$tmp/x")" ]; then
    cp -R "$tmp/x/$(ls -A "$tmp/x")/." "$dest/" || return 1
  else
    cp -R "$tmp/x/." "$dest/" || return 1
  fi
  rm -rf "$tmp"
}
step "Fetch Coot's reference structures" fetch_resource reference-structures reference-structures
step "Fetch Coot's monomer library"      fetch_resource monomers lib/data/monomers

# --- the launcher the Coot 1 task looks for ----------------------------------
# Written under a temporary name and only switched on after Coot answers.
GLIB="$(opt glib)"
cat > "$LAUNCHER.new" <<EOF
#!/bin/bash
# Starts the Coot built by ~/ccp4i2-fixes/bin/build-coot.sh.
# CCP4's own Python and library settings are cleared: this Coot uses Homebrew's.
unset PYTHONHOME DYLD_LIBRARY_PATH
export PYTHONPATH="$PREFIX/libexec/$PYSITE:$PREFIX/$PYSITE:$(opt numpy)/$PYSITE:$HB/$PYSITE"
export DYLD_FALLBACK_LIBRARY_PATH="$GLIB/lib:$HB/lib\${DYLD_FALLBACK_LIBRARY_PATH:+:\$DYLD_FALLBACK_LIBRARY_PATH}"
export GI_TYPELIB_PATH="$HB/lib/girepository-1.0\${GI_TYPELIB_PATH:+:\$GI_TYPELIB_PATH}"
export XDG_DATA_DIRS="$HB/share\${XDG_DATA_DIRS:+:\$XDG_DATA_DIRS}"
export PATH="$(dirname "$PYTHON"):$HB/bin:\$PATH"
exec "$PREFIX/bin/coot" "\$@"
EOF
chmod +x "$LAUNCHER.new"

say "- Ask the new Coot for its version (no window opens)"
if ANSWER="$("$LAUNCHER.new" --version 2>&1)" && [ -n "$ANSWER" ]; then
  printf '%s\n' "$ANSWER" | head -n 5 | sed 's/^/    /'
  mv "$LAUNCHER.new" "$LAUNCHER" || stop "could not put the launcher at $LAUNCHER"
  rm -f "$LAUNCHER.off"
else
  printf '%s\n' "$ANSWER" | tail -n 15 | sed 's/^/    /'
  printf '%s\n' "$ANSWER" >> "$LOG"
  # an earlier build's launcher would now start this one, so it is switched off too
  [ -e "$LAUNCHER" ] && mv "$LAUNCHER" "$LAUNCHER.off"
  stop "the built Coot did not start, so it is switched off and CCP4i2 uses CCP4's Coot. Launcher kept for testing: $LAUNCHER.new    Log: $LOG"
fi

say ""
say "Done. Coot is built in $PREFIX from the source in $SRC."
say "  - The Coot 1 task in CCP4i2 uses it from the next job (its log names the Coot it started)."
say "  - To try it by hand:      $LAUNCHER"
say "  - After editing the source:  bash $0 rebuild"
say "  - To go back to CCP4's Coot: bash $0 undo"
}

main "$@"
