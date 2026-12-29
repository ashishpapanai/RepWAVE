#!/bin/bash
# Usage: bash Tests/recofit/run.sh exercise_data.50.0000_multionly.mat [work folder]. Needs Node, Python 3, numpy, scipy, scikit-learn. About 5 minutes.
set -e
H=$(cd "$(dirname "$0")" && pwd); MAT=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); W=${2:-$(mktemp -d)}; mkdir -p "$W"; W=$(cd "$W" && pwd)
export OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 PYTHONWARNINGS="ignore::RuntimeWarning"
five(){ local p=() i; for i in 0 1 2 3 4; do "$@" $i & p+=($!); done; for i in "${p[@]}"; do wait $i; done; }
py(){ python3 "$H/$1" "${@:2}"; }
features(){ py features.py "$W" "$1" 5; }
py data.py "$MAT" "$W"; five features; five py finder.py "$W"; five py ending.py "$W"
five node "$H/votes.mjs" "$W"; five py rank.py "$W"; five node "$H/current.mjs" "$W"
echo "result hash $(cat "$W"/rank?.json | shasum -a 256 | cut -c1-16)"; py report.py "$W"
