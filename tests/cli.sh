# shellcheck shell=bash
# Sourced by the integration, functional and live tiers, after they set root: the program they run. TACKROOM_BIN names
# another build; the default is this repo's, run by the bash that runs the test. PROG is its path, TR the command, and
# RUN what goes before a link to PROG.
PROG=${TACKROOM_BIN:-$root/bin/tackroom} # bash-only: the default build
case $PROG in /*) ;; *) PROG=$PWD/$PROG ;; esac
if [ -n "${TACKROOM_BIN-}" ]; then RUN=(); else RUN=("$BASH"); fi
# shellcheck disable=SC2034 # the tests that source this use TR
TR=(${RUN[@]+"${RUN[@]}"} "$PROG")
