#!/bin/sh
# Records scenes (all of them without arguments) into $BUILD (default ~/.cache/bureauless-record).
# Needs tmux, rsvg-convert, ffmpeg, git and Claude Code.
set -e
here=$(cd "$(dirname "$0")" && pwd)
export BUILD="${BUILD:-${XDG_CACHE_HOME:-$HOME/.cache}/bureauless-record}"
# private: what is in it gets run (plugins) and published
mkdir -p "$BUILD" && chmod 700 "$BUILD"
[ -O "$BUILD" ] || { echo "$BUILD is not yours" >&2; exit 1; }
home="$BUILD/home"
# a small project for Claude to work in, under a home of its own
rm -rf "$home" && mkdir -p "$home/projects/weather/src" "$home/projects/notes" "$BUILD/plugins"
printf 'local M = {}\nfunction M.fetch_forecast(city) return http.get("/forecast?city=" .. city) end\nreturn M\n' \
  > "$home/projects/weather/src/api.lua"
for repo in vim-airline/vim-airline c0dorna/iris.nvim; do
  dir="$BUILD/plugins/${repo#*/}"
  [ -d "$dir" ] || git clone -q --depth 1 "https://github.com/$repo" "$dir"
done
cd "$here/scenes"
for scene in ${@:-$(ls *.py | sed 's/\.py$//')}; do
  echo "== $scene"
  PYTHONPATH="$here" python3 "$scene.py"
done
