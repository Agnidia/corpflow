#!/usr/bin/env bash
# @description effort-ladder.sh — the effort tier ladder, shared by everything that validates or
#   compares a tier: state-patch.sh (the `metadata.effort` enum gate), model-matrix-lib.sh,
#   effort-route.sh and their bats suites.
#
#   One definition, several consumers, for the same reason as sweep-stub-lib.sh: a tier that
#   one caller accepts and another rejects is the class of disagreement this file exists to
#   make impossible. The ladder itself is canonical in
#   `skills/shared/model-selection.md § Effort Levels`; this file is its executable copy and
#   the bats suite asserts the two agree.
#
#   Sources nothing, sets no options, does no work at load.
#
#   Symbols: EFFORT_ENUM, effort_rank.
#
# Minimum shell: bash 3.2+ (macOS default) — no associative arrays, no `local -n`.

# Constants are read by the sourcing consumers, never inside this file.
# shellcheck disable=SC2034

# Anti-execution guard — MUST be the first statement.
if [ "${BASH_SOURCE[0]:-$0}" = "$0" ]; then
  printf >&2 'effort-ladder.sh: this is a library — source it, do not execute it directly\n'
  exit 2
fi

# Include guard: a double source is a no-op rather than a re-assignment.
[ -n "${_CORPFLOW_EFFORT_LADDER:-}" ] && return 0
_CORPFLOW_EFFORT_LADDER=1

# Not `readonly`: the bats suites source this file more than once per process, and a second
# readonly assignment is rc 1, which kills a `set -e` caller.

# The whole tier vocabulary, in ascending order. Space-delimited so a `case`, a jq --argjson
# and the rank walk below all derive from one string.
EFFORT_ENUM='low medium high xhigh max'

# Splits EFFORT_ENUM into _el_arr under a KNOWN IFS. Every consumer sets its own IFS —
# state-patch.sh runs under `IFS=$'\n\t'` — and a bare `for t in $EFFORT_ENUM` there yields
# the whole enum as ONE word, so every lookup fails and every effort reads as off-ladder.
# `IFS=' ' read` scopes the override to the builtin instead of mutating the caller's shell.
_effort_split() {
  IFS=' ' read -r -a _el_arr <<< "$EFFORT_ENUM"
}

# 0-based position in EFFORT_ENUM; rc 2 and no output for anything not on the ladder.
# Callers use this to compare a requested tier against a resolved one.
effort_rank() { # <effort>
  _effort_split
  _el_i=0
  while [ "$_el_i" -lt "${#_el_arr[@]}" ]; do
    if [ "${_el_arr[$_el_i]}" = "${1:-}" ]; then
      printf '%s' "$_el_i"
      return 0
    fi
    _el_i=$((_el_i + 1))
  done
  return 2
}
