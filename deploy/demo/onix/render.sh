#!/bin/sh
# Fills the ${NAME} values of onix.yaml and routing/*.yaml from the environment, into the directory
# given (a Docker volume). Run by the render-a and render-b services of compose.yml, which pass each
# facility's values under the names the templates use. Stops if a value is not set at all; an empty
# value is written as empty. Prints no value: the keys are among them.
#
#   render.sh <template dir> <output dir>
set -eu

src=${1:?template directory}
out=${2:?output directory}

render() {
  awk -v file="$1" '
    {
      line = $0; done = ""
      while (match(line, /\$\{[A-Z_][A-Z0-9_]*\}/)) {
        name = substr(line, RSTART + 2, RLENGTH - 3)
        if (!(name in ENVIRON)) { printf "%s: %s is not set\n", file, name > "/dev/stderr"; failed = 1; exit 1 }
        done = done substr(line, 1, RSTART - 1) ENVIRON[name]
        line = substr(line, RSTART + RLENGTH)
      }
      print done line
    }
    END { if (failed) exit 1 }
  ' "$1" > "$2"
}

mkdir -p "$out/routing"
n=0
render "$src/onix.yaml" "$out/onix.yaml"
for f in "$src"/routing/*.yaml; do
  render "$f" "$out/routing/$(basename "$f")"
  n=$((n + 1))
done
echo "rendered onix.yaml and $n routing files into $out"
