#!/bin/bash
# Build the current Coot 1 from source on a Mac, into your home folder, for the
# CCP4i2 "Coot 1" task to use in place of the older Coot that CCP4 ships.
#
#   bash ~/ccp4i2-fixes/bin/build-coot.sh           build (first time: long)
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
BREW="$(command -v brew || true)"
[ -n "$BREW" ] || for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  [ -x "$b" ] && BREW="$b" && break
done
HAVE_CLT=yes
xcode-select -p >/dev/null 2>&1 || HAVE_CLT=no
ARCH="$(uname -m)"
FREE_GB="$(df -g "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"

say "Coot build: looking at this Mac"
say "  processor:                   $ARCH"
say "  Apple command line tools:    $HAVE_CLT"
say "  Homebrew:                    ${BREW:-not installed}"
say "  free space in home (GB):     ${FREE_GB:-unknown}"
say "  Coot source folder:          $SRC $([ -d "$SRC/.git" ] && echo '(present)' || echo '(not yet)')"
say "  built Coot:                  $([ -x "$LAUNCHER" ] && echo "$LAUNCHER" || echo 'not yet')"

PROBLEMS=0
if [ "$HAVE_CLT" = no ]; then
  PROBLEMS=1
  say ""
  say "Apple's command line tools (the compiler) are missing. Install them with:"
  say "    xcode-select --install"
fi
if [ -z "$BREW" ]; then
  PROBLEMS=1
  say ""
  say "Homebrew is missing. It supplies the libraries Coot is built on. Its own"
  say "installer (from https://brew.sh) is this one line; it asks for your password:"
  say '    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  say "Then run this script again."
fi
if [ -n "$FREE_GB" ] && [ "$FREE_GB" -lt 15 ] 2>/dev/null; then
  PROBLEMS=1
  say ""
  say "Less than 15 GB free. The libraries and the build need room; free some space first."
fi
if [ "$ARCH" != arm64 ]; then
  say ""
  say "Note: this is an Intel Mac. Homebrew has ready-made Coot libraries for Apple"
  say "Silicon only, so here it would compile them all itself, which takes hours."
fi

if [ "$MODE" = check ]; then
  say ""
  [ "$PROBLEMS" = 0 ] && say "Check finished: ready to build. Nothing was changed." \
                      || say "Check finished: see above for what is needed first. Nothing was changed."
  exit 0
fi
[ "$PROBLEMS" = 0 ] || stop "see above for what is needed first. Nothing was changed."

mkdir -p "$LOGDIR" || stop "cannot create $LOGDIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$LOGDIR/build-$STAMP.log"
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

# run a step, keeping its output in the log; on failure show the end of it
step() {
  local title="$1"; shift
  say "- $title"
  { echo; echo "===== $title"; echo "+ $*"; } >> "$LOG"
  if ! "$@" >> "$LOG" 2>&1; then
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
  say ""
  say "This will: install Coot's libraries with Homebrew (several GB, downloads),"
  say "fetch the Coot source into $SRC, and compile it into $PREFIX."
  say "Expect the compile to take a good part of an hour. CCP4 is not touched."
  printf 'Go ahead? [y/N] '
  { read ANSWER < /dev/tty; } 2>/dev/null || read ANSWER
  case "$ANSWER" in y|Y|yes|YES) ;; *) say "Nothing was changed."; exit 0;; esac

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
