#!/usr/bin/env zsh
#
# Usage: test/bench.zsh [-r /path/to/upstream/gitstatus.plugin.zsh] DIR...
#
# Prints how long a status query takes in each DIR: the first one, then the median of 20 full
# queries and of 20 branch-only (-p) queries. With -r, does the same for gitstatusd.

[[ -t 0 && -t 1 ]] || { cmd=($0 "$@"); exec script -qec "${(j: :)${(@q)cmd}}" /dev/null }
[[ -o interactive ]] || exec zsh -fi $0 "$@"

emulate zsh -o extended_glob -o no_aliases
zmodload zsh/datetime zsh/zutil
zparseopts -D -E r:=ref

# Usage: measure SUFFIX NAME DIR [FLAG]. Sets REPLY to milliseconds.
function measure() {
  local -F start=EPOCHREALTIME
  gitstatus_query$1 -d $3 -t 120 $4 $2
  REPLY=$(( (EPOCHREALTIME - start) * 1000 ))
}

# Usage: median SUFFIX NAME DIR [FLAG]
function median() {
  local -a t
  repeat 20; do measure "$@"; t+=$REPLY; done
  REPLY=${${(on)t}[10]}
}

function bench() {
  local suf=$1 label=$2 dir first
  gitstatus_start$suf -s -1 -u -1 -c -1 -d -1 B || return
  for dir in $dirs; do
    measure "$suf" B $dir; first=$REPLY
    local result=$VCS_STATUS_RESULT files=$VCS_STATUS_INDEX_SIZE
    median "$suf" B $dir; local full=$REPLY
    median "$suf" B $dir -p
    printf '%-10s %-12s %8d files  first %7.1f ms  full %7.1f ms  -p %7.1f ms  %s\n' \
      $label $result ${files:-0} $first $full $REPLY $dir
  done
  gitstatus_stop$suf B
}

typeset -ga dirs=("$@")
source ${0:A:h:h}/gitstatus/gitstatus.plugin.zsh ''
bench '' git
if (( $#ref )); then
  source $ref[2] _ref
  bench _ref gitstatusd
fi
