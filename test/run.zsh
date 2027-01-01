#!/usr/bin/env zsh
#
# Usage: test/run.zsh [/path/to/upstream/gitstatus.plugin.zsh]
#
# Builds fixture repos and checks VCS_STATUS_* for each of them, first with an empty git config
# and then with a config and a shell environment that try to break the parsing. With an argument,
# also compares every result with what gitstatusd reports for the same query.

# gitstatus.plugin.zsh is a no-op in non-interactive shells and needs a terminal for job control.
if [[ ! -t 0 || ! -t 1 ]]; then
  cmd=($0 "$@")
  [[ $OSTYPE == linux* ]] && exec script -qec "${(j: :)${(@q)cmd}}" /dev/null
  exec script -q /dev/null $cmd
fi
[[ -o interactive ]] || exec zsh -fi $0 "$@"

emulate zsh -o extended_glob -o no_aliases

# Absolute: the fixtures change the directory.
typeset -g root=${0:A:h:h} ref=${1:+$1:A}
typeset -g tmp=$(mktemp -d) && tmp=$tmp:A || exit
trap 'gitstatus_stop T; gitstatus_stop L; gitstatus_stop M; gitstatus_stop D; rm -rf -- $tmp' EXIT
typeset -gi failures checks
autoload -Uz is-at-least
zmodload -F zsh/stat b:zstat
typeset -g git_version=${${"$(command git version)"#git version }%% *}
# What the two backends are known to disagree on: the counts this backend doesn't compute, and
# remote.<name>.pushurl, which gitstatusd ignores.
typeset -g ignore='VCS_STATUS_(NUM_SKIP_WORKTREE|NUM_ASSUME_UNCHANGED|PUSH_REMOTE_URL)'

export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$tmp/gitconfig HOME=$tmp
: >$tmp/gitconfig

# Fixtures are built with a known config no matter what the backend is being tested with.
function g() {
  GIT_CONFIG_GLOBAL=/dev/null command git -c user.name=t -c user.email=t@t -c commit.gpgsign=false \
    -c init.defaultBranch=main -c protocol.file.allow=always -c advice.detachedHead=false "$@"
}

# Usage: [noparity=1] check LABEL NAME DIR [gitstatus_query flags]... -- VAR=VALUE...
#
# noparity is for the cases where this backend is meant to differ from gitstatusd.
function check() {
  local label=$1 name=$2 dir=$3 kv got
  shift 3
  local -a flags
  while [[ $1 != -- ]]; do flags+=$1; shift; done
  shift
  if ! gitstatus_query -d $dir -t 30 $flags $name; then
    print -r -- "FAIL [$mode] $label: gitstatus_query failed"
    (( ++failures ))
    return
  fi
  for kv; do
    (( ++checks ))
    got=${(P)${:-VCS_STATUS_${kv%%=*}}}
    [[ $got == "${kv#*=}" ]] && continue
    print -r -- "FAIL [$mode] $label: ${kv%%=*} is ${(qq)got}, want ${(qq)kv#*=}"
    (( ++failures ))
  done
  [[ -n $ref && -z $noparity ]] || return 0
  local ours=$(typeset -m "VCS_STATUS_*~$ignore")
  gitstatus_query_ref -d $dir -t 30 $flags REF_$name
  if [[ $VCS_STATUS_RESULT == norepo-sync && $ours != *RESULT=norepo-sync* ]]; then
    print -r -- "[$mode] $label: gitstatusd cannot read the repository"
    return
  fi
  (( ++checks ))
  [[ $ours == "$(typeset -m "VCS_STATUS_*~$ignore")" ]] && return
  print -r -- "FAIL [$mode] $label: differs from gitstatusd (<) :"
  diff <(typeset -m "VCS_STATUS_*~$ignore") <(print -r -- $ours)
  (( ++failures ))
}

# Usage: conflicts DIR [git init flags]...
#
# The same states have to be detected with any ref storage and hash.
function conflicts() {
  local d=$1
  shift
  g init -q "$@" $d
  print a >$d/f; g -C $d add f; g -C $d commit -qm one
  g -C $d branch side
  print b >$d/f; g -C $d commit -qam two
  g -C $d checkout -q side
  print c >$d/f; g -C $d commit -qam three
  g -C $d checkout -q main
  check "$d clean" T $d -- RESULT=ok-sync LOCAL_BRANCH=main ACTION= NUM_CONFLICTED=0 \
    COMMIT=$(g -C $d rev-parse HEAD) COMMIT_SUMMARY=two

  g -C $d merge side &>/dev/null
  check "$d merge" T $d -- ACTION=merge NUM_CONFLICTED=1 HAS_CONFLICTED=1 NUM_STAGED=0 NUM_UNSTAGED=0
  g -C $d merge --abort

  g -C $d rebase side &>/dev/null
  check "$d rebase" T $d -- ACTION='rebase-i 1/1' NUM_CONFLICTED=1 LOCAL_BRANCH=
  g -C $d rebase --abort

  g -C $d cherry-pick side &>/dev/null
  check "$d cherry-pick" T $d -- ACTION=cherry NUM_CONFLICTED=1
  g -C $d cherry-pick --abort

  g -C $d revert --no-edit HEAD~1 &>/dev/null
  check "$d revert" T $d -- ACTION=revert NUM_CONFLICTED=1
  g -C $d revert --abort

  g -C $d bisect start &>/dev/null
  check "$d bisect" T $d -- ACTION=bisect
  g -C $d bisect reset &>/dev/null
}

# Repositories and directory names that try to make the backend run code, corrupt the response or
# report a state that isn't there.
function hostile_repos() {
  local hook=$tmp/hook
  print -r -- $'#!/bin/sh\n: >'$tmp/executed >$hook
  chmod +x $hook

  # A directory inside a repository that passes for a bare repository with its own config.
  g init -q embed
  g clone -q --bare main embed/docs
  g -C embed/docs config core.fsmonitor $hook
  noparity=1 check 'embedded bare repo' T $tmp/embed/docs -- RESULT=norepo-sync
  g -C embed/docs config core.bare false
  g -C embed/docs config core.worktree $tmp/main
  noparity=1 check 'embedded repo with a work tree' T $tmp/embed/docs -- RESULT=norepo-sync
  (( ++checks ))
  if [[ -e $tmp/executed ]]; then
    print -r -- "FAIL [$mode] embedded repo: its fsmonitor hook has been run"
    (( ++failures ))
  fi

  # Protocol separators and arithmetic in what the daemon parses.
  local d
  for d in $'sep\x1flimit[$(: >'$tmp$'/executed)]' $'sep\x1e0 : >'$tmp/executed $'new\nline'; do
    mkdir -p -- $tmp/$d
    g clone -q main $tmp/$d/repo
    noparity=1 check "directory ${(qqqq)d}" T $tmp/$d/repo -- RESULT=norepo-sync
  done
  # Names that are keys of the daemon's caches; the second query of each is answered from them.
  d=$'we]ird[$(: >'$tmp$'/executed)]\\ "q" \'s\' `x`'
  g clone -q main $tmp/$d
  g -C $tmp/$d checkout -q -b $'br]an"ch'
  repeat 2; do
    check 'odd names in caches' T $tmp/$d -- RESULT=ok-sync WORKDIR=$tmp/$d LOCAL_BRANCH=$'br]an"ch'
  done

  # A directory that is in a different repository, or in none, by the next query.
  g init -q moved
  mkdir moved/sub
  g -C moved commit -q --allow-empty -m one
  check 'before nested init' T $tmp/moved/sub -- WORKDIR=$tmp/moved COMMIT_SUMMARY=one
  g init -q moved/sub
  check 'nested init' T $tmp/moved/sub -- WORKDIR=$tmp/moved/sub COMMIT_SUMMARY=
  rm -rf moved/sub/.git moved/.git
  check 'repository removed' T $tmp/moved/sub -- RESULT=norepo-sync
  g init -q moved
  check 'repository is back' T $tmp/moved/sub -- RESULT=ok-sync WORKDIR=$tmp/moved

  print -rnu $_GITSTATUS_REQ_FD_T -- $'0 :\x1f'$tmp$'/main\x1flimit[$(: >'$tmp$'/executed)]\x1e'
  print -rnu $_GITSTATUS_REQ_FD_T -- $'0 :\x1f'$tmp$'/main\x1e'
  check 'after malformed requests' T $tmp/main -- RESULT=ok-sync LOCAL_BRANCH=main
  (( ++checks ))
  if [[ -e $tmp/executed ]]; then
    print -r -- "FAIL [$mode] hostile names: code from a directory name or a request has been run"
    (( ++failures ))
  fi

  # Tags that change while HEAD stays.
  g init -q tags
  g -C tags commit -q --allow-empty -m one
  check 'no tag' T $tmp/tags -- TAG=
  g -C tags tag b
  check 'tag' T $tmp/tags -- TAG=b
  g -C tags tag -a a -m annotated
  check 'annotated tag that sorts first' T $tmp/tags -- TAG=b
  g -C tags tag c
  check 'tag that sorts last' T $tmp/tags -- TAG=c
  g -C tags tag -d c
  check 'tag deleted' T $tmp/tags -- TAG=b
  g -C tags pack-refs --all
  g -C tags tag d
  check 'tag next to packed tags' T $tmp/tags -- TAG=d

  # The daemon at its limit of processes. Root has no such limit.
  if (( EUID && $+commands[prlimit] && $+commands[pgrep] )); then
    local -a pids=(${(f)"$(pgrep -g $GITSTATUS_DAEMON_PID_T)"})
    local pid nproc=$(prlimit --pid=$pids[1] --nproc --noheadings -o SOFT)
    for pid in $pids; do prlimit --pid=$pid --nproc=1:; done
    noparity=1 check 'git cannot be started' T $tmp/main -- RESULT=norepo-sync
    for pid in $pids; do prlimit --pid=$pid --nproc=$nproc:; done
    check 'git can be started again' T $tmp/main -- RESULT=ok-sync LOCAL_BRANCH=main
  fi

  # Control characters in what ends up in the prompt.
  g init -q ctl
  print -rn -- $'\n  one\e]0;title\a\ttwo \r\n three\n \t\nfour\n\nbody' >$tmp/message
  g -C ctl commit -q --allow-empty --cleanup=verbatim -F $tmp/message
  check 'odd commit message' T $tmp/ctl -- COMMIT_SUMMARY='  one?]0;title??two three four'
  print -r -- ${(l:5000000::x:)} >$tmp/message
  g -C ctl commit -q --allow-empty -F $tmp/message
  check 'huge commit message' T $tmp/ctl -- COMMIT_SUMMARY=${(l:256::x:)}
  mkdir ctl/.git/rebase-merge
  print -r -- $'3\e[5m %F{red}\nmore' >ctl/.git/rebase-merge/msgnum
  print 7 >ctl/.git/rebase-merge/end
  check 'control characters in rebase state' T $tmp/ctl -- ACTION='rebase-m 3?[5m/7'
  rm -r ctl/.git/rebase-merge

  # A git that fails must not look like a clean repository.
  g clone -q main broken
  print garbage >broken/.git/index
  check 'corrupt index' T $tmp/broken -- RESULT=norepo-sync

  local fmt
  for fmt in sha1 sha256; do
    g init -q --object-format=$fmt split-$fmt
    : >split-$fmt/{1..300}
    # Files as new as the index are rewritten into it on the next write, leaving nothing shared.
    touch -t 202001010000 split-$fmt/*
    g -C split-$fmt add .
    g -C split-$fmt commit -qm one
    g -C split-$fmt config core.splitIndex true
    g -C split-$fmt update-index --split-index
    : >split-$fmt/new
    g -C split-$fmt add new
    check "split index, $fmt" T $tmp/split-$fmt -- INDEX_SIZE=301 NUM_STAGED=1
    (( ++checks ))
    if (( $(zstat +size split-$fmt/.git/index) > 4096 )); then
      print -r -- "FAIL [$mode] split index, $fmt: the fixture's index isn't split"
      (( ++failures ))
    fi
    g -C split-$fmt config core.splitIndex false
    g -C split-$fmt update-index --no-split-index
    check "index no longer split, $fmt" T $tmp/split-$fmt -- INDEX_SIZE=301
  done
}

function fixtures() {
  cd -q $tmp
  mkdir plain
  check 'not a repo' T $tmp/plain -- RESULT=norepo-sync WORKDIR=
  check 'missing directory' T $tmp/nope -- RESULT=norepo-sync

  g init -q empty
  check 'no commits' T $tmp/empty -- RESULT=ok-sync WORKDIR=$tmp/empty COMMIT= LOCAL_BRANCH=main \
    TAG= STASHES=0 INDEX_SIZE=0 COMMIT_SUMMARY=

  g init -q main
  cd -q main
  print 1 >a; print 1 >b; print 1 >c; print 1 >d
  g add .
  g commit -qm $'first line\nsecond line\n\nbody'
  g tag v1
  g tag -a v2 -m annotated
  print 2 >a; g stash -q
  print 2 >a                 # unstaged
  g rm -q b                  # staged, deleted
  rm c                       # unstaged, deleted
  g mv d d2                  # staged: one deleted, one new
  print 1 >e; g add e        # staged, new
  mkdir dir 'sp ace'
  : >u1 >dir/u2 >dir/u3 >$'new\nline'
  # APFS refuses names that aren't UTF-8.
  { : >'sp ace/'$'\xff' } 2>/dev/null || : >'sp ace/x'
  cd -q $tmp
  local -a main=(
    RESULT=ok-sync WORKDIR=$tmp/main COMMIT=$(g -C main rev-parse HEAD) LOCAL_BRANCH=main
    REMOTE_NAME= REMOTE_BRANCH= REMOTE_URL= ACTION= TAG=v2 STASHES=1 INDEX_SIZE=4
    NUM_STAGED=4 NUM_STAGED_NEW=2 NUM_STAGED_DELETED=2 NUM_UNSTAGED=2 NUM_UNSTAGED_DELETED=1
    NUM_CONFLICTED=0 HAS_STAGED=1 HAS_UNSTAGED=1 HAS_CONFLICTED=0 HAS_UNTRACKED=1
    COMMITS_AHEAD=0 COMMITS_BEHIND=0 COMMIT_SUMMARY='first line second line' COMMIT_ENCODING=)
  check 'changes' T $tmp/main -- $main NUM_UNTRACKED=4
  check 'subdirectory' T $tmp/main/dir -- $main NUM_UNTRACKED=4
  check 'inside .git' T $tmp/main/.git/refs -- $main NUM_UNTRACKED=4
  check 'limits and -e' L $tmp/main -- NUM_STAGED=1 NUM_UNSTAGED=1 NUM_UNTRACKED=5 HAS_UNTRACKED=1
  check 'default limits' D $tmp/main -- NUM_STAGED=1 NUM_STAGED_NEW=1 NUM_STAGED_DELETED=1 \
    NUM_UNSTAGED=1 NUM_UNSTAGED_DELETED=1 NUM_UNTRACKED=1
  check 'index over -m' M $tmp/main -- LOCAL_BRANCH=main INDEX_SIZE=4 HAS_UNSTAGED=-1 \
    HAS_UNTRACKED=-1 NUM_UNSTAGED=0 STASHES=1 TAG=v2 NUM_STAGED=4 NUM_STAGED_NEW=2 \
    NUM_STAGED_DELETED=2
  check 'no commits, index over -m' M $tmp/empty -- LOCAL_BRANCH=main NUM_STAGED=0
  check 'query -p' T $tmp/main -p -- LOCAL_BRANCH=main INDEX_SIZE=0 NUM_STAGED=0 NUM_UNSTAGED=0 \
    NUM_UNTRACKED=0 STASHES=1 TAG=v2
  GIT_DIR=$tmp/main/.git check 'GIT_DIR' T $tmp/plain -- $main NUM_UNTRACKED=4

  unset VCS_STATUS_RESULT
  gitstatus_query -d $tmp/main -t 0 -c 'typeset -g async_result=$VCS_STATUS_RESULT:$VCS_STATUS_TAG' T
  local first=$VCS_STATUS_RESULT
  gitstatus_process_results -t 30 T
  (( ++checks ))
  if [[ $first:$async_result != tout:ok-async:v2 ]]; then
    print -r -- "FAIL [$mode] async: got $first:$async_result"
    (( ++failures ))
  fi

  g -C main config bash.showDirtyState false
  g -C main config bash.showUntrackedFiles false
  check 'bash.* config' T $tmp/main -- NUM_STAGED=0 NUM_UNSTAGED=0 NUM_UNTRACKED=0 STASHES=1
  g -C main config --unset bash.showDirtyState
  g -C main config --unset bash.showUntrackedFiles

  g clone -q --bare main bare.git
  check 'bare' T $tmp/bare.git -- RESULT=norepo-sync
  GIT_DIR=$tmp/bare.git check 'bare GIT_DIR' T $tmp/plain -- RESULT=norepo-sync

  hostile_repos

  # Not in main: extensions.relativeWorktrees would hide that repo from gitstatusd.
  g init -q rel
  print 1 >rel/f; g -C rel add f; g -C rel commit -qm one; g -C rel tag v2
  local -a relative
  is-at-least 2.48 $git_version && relative=(--relative-paths)
  g -C rel worktree add -q $relative -b wt ../rel-wt
  check 'relative worktree' T $tmp/rel-wt -- RESULT=ok-sync WORKDIR=$tmp/rel-wt LOCAL_BRANCH=wt \
    TAG=v2 NUM_STAGED=0 INDEX_SIZE=1

  g -C rel-wt checkout -q --detach HEAD
  check 'detached' T $tmp/rel-wt -- LOCAL_BRANCH= COMMIT=$(g -C rel rev-parse HEAD) TAG=v2

  g init -q up
  print 1 >up/f; g -C up add f; g -C up commit -qm one
  g clone -q up clone
  check 'no push remote' T $tmp/clone -- REMOTE_NAME=origin COMMITS_AHEAD=0 PUSH_REMOTE_NAME= \
    PUSH_COMMITS_AHEAD=0
  g -C clone commit -q --allow-empty -m 'not pushed'
  check 'ahead, no push remote' T $tmp/clone -- COMMITS_AHEAD=1 PUSH_REMOTE_NAME= PUSH_COMMITS_AHEAD=0
  g -C clone config push.default current
  check 'push.default' T $tmp/clone -- COMMITS_AHEAD=1 PUSH_REMOTE_NAME= PUSH_COMMITS_AHEAD=0
  g -C clone reset -q --hard HEAD~1
  g init -q --bare fork.git
  g -C clone remote add fork $tmp/fork.git
  g -C clone config remote.pushDefault fork
  check 'push remote without the branch' T $tmp/clone -- PUSH_REMOTE_NAME= PUSH_COMMITS_AHEAD=0
  g -C clone commit -q --allow-empty -m two
  g -C clone push -q fork main
  g -C clone config remote.fork.pushurl ssh://push.example/fork
  g -C clone commit -q --allow-empty -m 'three wip'
  g -C up commit -q --allow-empty -m other
  g -C clone fetch -q origin
  g -C clone config url.https://example.org/.insteadOf $tmp:h/
  g -C clone config url.https://wrong.example/.insteadOf /
  check 'remotes' T $tmp/clone -- LOCAL_BRANCH=main REMOTE_NAME=origin REMOTE_BRANCH=main \
    REMOTE_URL=https://example.org/$tmp:t/up COMMITS_AHEAD=2 COMMITS_BEHIND=1 PUSH_REMOTE_NAME=fork \
    PUSH_REMOTE_URL=ssh://push.example/fork PUSH_COMMITS_AHEAD=1 PUSH_COMMITS_BEHIND=0 \
    COMMIT_SUMMARY='three wip' NUM_STAGED=0 NUM_UNSTAGED=0 NUM_UNTRACKED=0
  g -C clone update-ref -d refs/remotes/origin/main
  check 'upstream is gone' T $tmp/clone -- LOCAL_BRANCH=main REMOTE_NAME= REMOTE_BRANCH= \
    REMOTE_URL= COMMITS_AHEAD=0 COMMITS_BEHIND=0 PUSH_REMOTE_NAME=fork PUSH_COMMITS_AHEAD=1

  conflicts $tmp/files
  is-at-least 2.45 $git_version || return 0
  conflicts $tmp/reftable-sha256 --ref-format=reftable --object-format=sha256
  check 'sha256' T $tmp/reftable-sha256 -- COMMIT=$(g -C reftable-sha256 rev-parse HEAD)
}

typeset -g mode=${GITSTATUS_TEST_MODE:-plain}
if [[ $mode == hostile ]]; then
  # Every setting below changes what some git command prints by default.
  >$tmp/gitconfig <<<'
[status]
  short = true
  branch = false
  showStash = false
  aheadBehind = false
  renames = copies
  relativePaths = false
  submoduleSummary = true
[diff]
  renames = copies
  ignoreSubmodules = all
[color]
  ui = always
[column]
  ui = always
[core]
  quotePath = true
  pager = false
[pager]
  status = true
  config = true
[log]
  showSignature = true
[format]
  pretty = oneline
[i18n]
  logOutputEncoding = latin1
[tag]
  sort = version:refname
[branch]
  sort = -committerdate
[alias]
  status = !false
[push]
  default = current
[safe]
  bareRepository = all
'
  function git() { return 1 }
  export GIT_DIR=/nonexistent GIT_WORK_TREE=/ GIT_INDEX_FILE=/nonexistent
fi

source $root/gitstatus/gitstatus.plugin.zsh ''
gitstatus_start -s -1 -u -1 -c -1 -d -1 T &&
  gitstatus_start -d -1 -e L &&
  gitstatus_start D &&
  gitstatus_start -s -1 -u -1 -c -1 -d -1 -m 0 M || exit
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

if [[ -n $ref ]]; then
  source $ref _ref
  # Different names: the state of a daemon is in global parameters named after it.
  gitstatus_start_ref -s -1 -u -1 -c -1 -d -1 REF_T &&
    gitstatus_start_ref -d -1 -e REF_L &&
    gitstatus_start_ref REF_D &&
    gitstatus_start_ref -s -1 -u -1 -c -1 -d -1 -m 0 REF_M || exit
  pgrep -g $GITSTATUS_DAEMON_PID_REF_T -f gitstatusd >/dev/null ||
    { print -r -- "the reference isn't gitstatusd"; exit 1 }
fi

fixtures

print -r -- "[$mode] $checks checks, $failures failures"
if [[ $mode == plain ]] && (( ! failures )); then
  rm -rf -- $tmp
  GITSTATUS_TEST_MODE=hostile exec zsh -fi $root/test/run.zsh $ref
fi
exit $(( failures > 0 ))
