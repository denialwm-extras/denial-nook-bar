#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Installs the Nook Bar for Denial from the folder that this script is in.
# It says what it will do and asks before it changes anything.
set -eu

# Where the plugin looks for its programs.
programs=/usr/bin
source=https://github.com/denialwm/phonewave.git
commit=dfbb300b6f97a89752c9b9233d4975b6eec959ec
prefix=${PREFIX:-/usr}
work=

say() { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

usage() {
  say 'Usage: tool/install.sh' \
    '' \
    'Installs screen-record when it is missing, then adds this plugin to Denial' \
    'and applies the selection. It asks before it changes anything.' \
    '' \
    'PREFIX  where screen-record goes, /usr unless set'
}

clean() {
  if [ -n "$work" ]; then rm -rf -- "$work"; fi
}

# Whether files can be put in $prefix/bin, which may not be there yet.
writable() {
  dir=$prefix/bin
  while [ ! -e "$dir" ]; do dir=$(dirname -- "$dir"); done
  [ -d "$dir" ] && [ -w "$dir" ]
}

install_recorder() {
  work=$(mktemp -d)
  say '' "Downloading Phonewave $commit"
  git init -q "$work"
  GIT_TERMINAL_PROMPT=0 git -C "$work" fetch -q --depth 1 "$source" "$commit" ||
    fail 'Phonewave could not be downloaded. Nothing was installed.'
  git -C "$work" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$work" rev-parse HEAD)" = "$commit" ] ||
    fail 'This is not the expected version of Phonewave. Nothing was installed.'

  say 'Building screen-record'
  cd "$work/services/screen/screen-record"
  # The Makefile expects the program in its usual place.
  env -u CARGO_BUILD_TARGET CARGO_TARGET_DIR=target \
    cargo build --release --locked ||
    fail 'screen-record could not be built. Nothing was installed.'
  [ -f target/release/screen-record ] ||
    fail 'The build left no screen-record. Nothing was installed.'

  say "Installing $prefix/bin/screen-record"
  $sudo make install "PREFIX=$prefix" DESTDIR= TARGET= ||
    fail 'screen-record could not be installed. The plugin was not added.'
  cd "$plugin"
  clean
  work=
}

main() {
  case ${1-} in
    '') ;;
    -h | --help) usage; return ;;
    *) usage >&2; exit 2 ;;
  esac

  plugin=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
  grep -q '^name: licorice_nook_bar$' "$plugin/pubspec.yaml" 2>/dev/null ||
    fail 'Run this script from inside the Nook Bar for Denial folder.'
  [ "$(id -u)" != 0 ] ||
    fail 'Run this as your own user. It asks for sudo only where it is needed.'
  has denial-plugins || fail 'denial-plugins was not found. Install Denial first.'
  case $prefix in
    /*) ;;
    *) fail 'PREFIX must be a full path.' ;;
  esac

  sudo=
  recorder=yes
  if ! has screen-record; then
    recorder=no
    for name in git cargo make; do
      has "$name" || fail "$name is needed to build screen-record."
    done
    if ! writable; then
      has sudo || fail "sudo is needed to install into $prefix/bin."
      sudo=sudo
    fi
  fi

  say 'This will:'
  if [ "$recorder" = yes ]; then
    say "  - keep screen-record, found at $(command -v screen-record)"
  else
    say '  - download Phonewave from GitHub into a temporary folder, at commit' \
      "    $commit" \
      '  - build its screen-record with cargo, which downloads its libraries and,' \
      '    with rustup, the Rust version that it asks for' \
      "  - install $prefix/bin/screen-record${sudo:+, using sudo}"
  fi
  say '  - run denial-plugins add with this folder, which has to stay where it is:' \
    "    $plugin" \
    '  - run denial-plugins apply, which builds all the plugins you selected and' \
    '    switches the desktop to them'

  missing=
  for name in grim slurp gpu-screen-recorder ffmpeg; do
    [ -x "$programs/$name" ] || missing="$missing $name"
  done
  if [ -n "$missing" ]; then
    say '' "Not found in $programs:$missing" \
      'This script does not install them. Until you do, these do not work:'
    for name in $missing; do
      case $name in
        grim) say '  - grim: screenshots' ;;
        slurp) say '  - slurp: capturing a region' ;;
        gpu-screen-recorder) say "  - gpu-screen-recorder: the sidebar's recording" ;;
        ffmpeg) say '  - ffmpeg: video banners, and screen-record' ;;
      esac
    done
  fi

  printf '\nContinue? [y/N] '
  answer=
  read -r answer || say ''
  case $answer in
    y | Y | yes | Yes | YES) ;;
    *) say 'Nothing was changed.'; exit 1 ;;
  esac

  trap clean EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  if [ "$recorder" = no ]; then
    install_recorder
    has screen-record ||
      say "Note: $prefix/bin is not on your PATH, so Denial may not find screen-record."
  fi

  say '' 'Adding the plugin'
  denial-plugins add "$plugin" ||
    fail 'The plugin could not be added. The desktop was not changed.'
  denial-plugins apply ||
    fail 'The selection was not applied. See denial-plugins status. To take the
plugin out of the selection, run denial-plugins remove licorice_nook_bar.'
  say '' 'Done. denial-plugins status shows what runs now.' \
    'To go back to the plugins that ran before, run denial-plugins undo.'
}

main "$@"
