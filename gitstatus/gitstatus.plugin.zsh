# Zsh bindings for gitstatus.
#
# ------------------------------------------------------------------
#
# Example: Start gitstatusd, send it a request, wait for response and print it.
#
#   source ~/gitstatus/gitstatus.plugin.zsh
#   gitstatus_start MY
#   gitstatus_query -d $PWD MY
#   typeset -m 'VCS_STATUS_*'
#
# Output:
#
#   VCS_STATUS_ACTION=''
#   VCS_STATUS_COMMIT=c000eddcff0fb38df2d0137efe24d9d2d900f209
#   VCS_STATUS_COMMITS_AHEAD=0
#   VCS_STATUS_COMMITS_BEHIND=0
#   VCS_STATUS_COMMIT_ENCODING=''
#   VCS_STATUS_COMMIT_SUMMARY='pull upstream changes from gitstatus'
#   VCS_STATUS_HAS_CONFLICTED=0
#   VCS_STATUS_HAS_STAGED=0
#   VCS_STATUS_HAS_UNSTAGED=1
#   VCS_STATUS_HAS_UNTRACKED=1
#   VCS_STATUS_INDEX_SIZE=33
#   VCS_STATUS_LOCAL_BRANCH=master
#   VCS_STATUS_NUM_ASSUME_UNCHANGED=0
#   VCS_STATUS_NUM_CONFLICTED=0
#   VCS_STATUS_NUM_STAGED=0
#   VCS_STATUS_NUM_UNSTAGED=1
#   VCS_STATUS_NUM_SKIP_WORKTREE=0
#   VCS_STATUS_NUM_STAGED_NEW=0
#   VCS_STATUS_NUM_STAGED_DELETED=0
#   VCS_STATUS_NUM_UNSTAGED_DELETED=0
#   VCS_STATUS_NUM_UNTRACKED=1
#   VCS_STATUS_PUSH_COMMITS_AHEAD=0
#   VCS_STATUS_PUSH_COMMITS_BEHIND=0
#   VCS_STATUS_PUSH_REMOTE_NAME=''
#   VCS_STATUS_PUSH_REMOTE_URL=''
#   VCS_STATUS_REMOTE_BRANCH=master
#   VCS_STATUS_REMOTE_NAME=origin
#   VCS_STATUS_REMOTE_URL=git@github.com:romkatv/powerlevel10k.git
#   VCS_STATUS_RESULT=ok-sync
#   VCS_STATUS_STASHES=0
#   VCS_STATUS_TAG=''
#   VCS_STATUS_WORKDIR=/home/romka/powerlevel10k

[[ -o 'interactive' ]] || 'return'

# Temporarily change options.
'builtin' 'local' '-a' '_gitstatus_opts'
[[ ! -o 'aliases'         ]] || _gitstatus_opts+=('aliases')
[[ ! -o 'sh_glob'         ]] || _gitstatus_opts+=('sh_glob')
[[ ! -o 'no_brace_expand' ]] || _gitstatus_opts+=('no_brace_expand')
'builtin' 'setopt' 'no_aliases' 'no_sh_glob' 'brace_expand'

autoload -Uz add-zsh-hook        || return
zmodload zsh/datetime zsh/system || return
zmodload -F zsh/files b:zf_rm    || return

typeset -g _gitstatus_plugin_dir"${1:-}"="${${(%):-%x}:A:h}"

# Retrieves status of a git repo from a directory under its working tree.
#
## Usage: gitstatus_query [OPTION]... NAME
#
#   -d STR    Directory to query. Defaults to the current directory. Has no effect if GIT_DIR
#             is set.
#   -c STR    Callback function to call once the results are available. Called only after
#             gitstatus_query returns 0 with VCS_STATUS_RESULT=tout.
#   -t FLOAT  Timeout in seconds. Negative value means infinity. Will block for at most this long.
#             If no results are available by then: if -c isn't specified, will return 1; otherwise
#             will set VCS_STATUS_RESULT=tout and return 0.
#   -p        Don't compute anything that requires reading Git index. If this option is used,
#             the following parameters will be 0: VCS_STATUS_INDEX_SIZE,
#             VCS_STATUS_{NUM,HAS}_{STAGED,UNSTAGED,UNTRACKED,CONFLICTED}.
#
# On success sets VCS_STATUS_RESULT to one of the following values:
#
#   tout         Timed out waiting for data; will call the user-specified callback later.
#   norepo-sync  The directory isn't a git repo.
#   ok-sync      The directory is a git repo.
#
# When the callback is called, VCS_STATUS_RESULT is set to one of the following values:
#
#   norepo-async  The directory isn't a git repo.
#   ok-async      The directory is a git repo.
#
# If VCS_STATUS_RESULT is ok-sync or ok-async, additional variables are set:
#
#   VCS_STATUS_WORKDIR              Git repo working directory. Not empty.
#   VCS_STATUS_COMMIT               Commit hash that HEAD is pointing to. Either 40 hex digits or
#                                   empty if there is no HEAD (empty repo).
#   VCS_STATUS_COMMIT_ENCODING      Encoding of the HEAD's commit message. Empty value means UTF-8.
#   VCS_STATUS_COMMIT_SUMMARY       The first paragraph of the HEAD's commit message as one line.
#   VCS_STATUS_LOCAL_BRANCH         Local branch name or empty if not on a branch.
#   VCS_STATUS_REMOTE_NAME          The remote name, e.g. "upstream" or "origin".
#   VCS_STATUS_REMOTE_BRANCH        Upstream branch name. Can be empty.
#   VCS_STATUS_REMOTE_URL           Remote URL. Can be empty.
#   VCS_STATUS_ACTION               Repository state, A.K.A. action. Can be empty.
#   VCS_STATUS_INDEX_SIZE           The number of files in the index.
#   VCS_STATUS_NUM_STAGED           The number of staged changes.
#   VCS_STATUS_NUM_CONFLICTED       The number of conflicted changes.
#   VCS_STATUS_NUM_UNSTAGED         The number of unstaged changes.
#   VCS_STATUS_NUM_UNTRACKED        The number of untracked files.
#   VCS_STATUS_HAS_STAGED           1 if there are staged changes, 0 otherwise.
#   VCS_STATUS_HAS_CONFLICTED       1 if there are conflicted changes, 0 otherwise.
#   VCS_STATUS_HAS_UNSTAGED         1 if there are unstaged changes, 0 if there aren't, -1 if
#                                   unknown.
#   VCS_STATUS_NUM_STAGED_NEW       The number of staged new files. Note that renamed files
#                                   are reported as deleted plus new.
#   VCS_STATUS_NUM_STAGED_DELETED   The number of staged deleted files. Note that renamed files
#                                   are reported as deleted plus new.
#   VCS_STATUS_NUM_UNSTAGED_DELETED The number of unstaged deleted files. Note that renamed files
#                                   are reported as deleted plus new.
#   VCS_STATUS_HAS_UNTRACKED        1 if there are untracked files, 0 if there aren't, -1 if
#                                   unknown.
#   VCS_STATUS_COMMITS_AHEAD        Number of commits the current branch is ahead of upstream.
#                                   Non-negative integer.
#   VCS_STATUS_COMMITS_BEHIND       Number of commits the current branch is behind upstream.
#                                   Non-negative integer.
#   VCS_STATUS_STASHES              Number of stashes. Non-negative integer.
#   VCS_STATUS_TAG                  The last tag (in lexicographical order) that points to the same
#                                   commit as HEAD.
#   VCS_STATUS_PUSH_REMOTE_NAME     The push remote name, e.g. "upstream" or "origin".
#   VCS_STATUS_PUSH_REMOTE_URL      Push remote URL. Can be empty.
#   VCS_STATUS_PUSH_COMMITS_AHEAD   Number of commits the current branch is ahead of push remote.
#                                   Non-negative integer.
#   VCS_STATUS_PUSH_COMMITS_BEHIND  Number of commits the current branch is behind push remote.
#                                   Non-negative integer.
#   VCS_STATUS_NUM_SKIP_WORKTREE    The number of files in the index with skip-worktree bit set.
#                                   Non-negative integer.
#   VCS_STATUS_NUM_ASSUME_UNCHANGED The number of files in the index with assume-unchanged bit set.
#                                   Non-negative integer.
#
# The point of reporting -1 via VCS_STATUS_HAS_* is to allow the command to skip scanning files in
# large repos. See -m flag of gitstatus_start.
#
# gitstatus_query returns an error if gitstatus_start hasn't been called in the same shell or
# the call had failed.
#
#       !!!!! WARNING: CONCURRENT CALLS WITH THE SAME NAME ARE NOT ALLOWED !!!!!
#
# It's illegal to call gitstatus_query if the last asynchronous call with the same NAME hasn't
# completed yet. If you need to issue concurrent requests, use different NAME arguments.
function gitstatus_query"${1:-}"() {
  emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent

  local fsuf=${${(%):-%N}#gitstatus_query}

  unset VCS_STATUS_RESULT

  local opt dir callback OPTARG
  local -i no_diff OPTIND
  local -F timeout=-1
  while getopts ":d:c:t:p" opt; do
    case $opt in
      +p) no_diff=0;;
      p)  no_diff=1;;
      d)  dir=$OPTARG;;
      c)
        if [[ $OPTARG == *[$'\x1e\x1f']* ]]; then
          print -ru2 -- "gitstatus_query: invalid -c argument: ${(V)OPTARG}"
          return 1
        fi
        callback=$OPTARG
      ;;
      t)
        if [[ $OPTARG != (|+|-)<->(|.<->)(|[eE](|-|+)<->) ]]; then
          print -ru2 -- "gitstatus_query: invalid -t argument: $OPTARG"
          return 1
        fi
        timeout=OPTARG
      ;;
      \?) print -ru2 -- "gitstatus_query: invalid option: $OPTARG"           ; return 1;;
      :)  print -ru2 -- "gitstatus_query: missing required argument: $OPTARG"; return 1;;
      *)  print -ru2 -- "gitstatus_query: invalid option: $opt"              ; return 1;;
    esac
  done

  if (( OPTIND != ARGC )); then
    print -ru2 -- "gitstatus_query: exactly one positional argument is required"
    return 1
  fi

  local name=$*[OPTIND]
  if [[ $name != [[:IDENT:]]## ]]; then
    print -ru2 -- "gitstatus_query: invalid positional argument: $name"
    return 1
  fi

  (( _GITSTATUS_STATE_$name == 2 )) || return

  if [[ -z $GIT_DIR ]]; then
    if [[ $dir != /* ]]; then
      if [[ $PWD == /* && $PWD -ef . ]]; then
        dir=$PWD/$dir
      else
        dir=${dir:a}
      fi
    fi
  else
    if [[ $GIT_DIR == /* ]]; then
      dir=:$GIT_DIR
    elif [[ $PWD == /* && $PWD -ef . ]]; then
      dir=:$PWD/$GIT_DIR
    else
      dir=:${GIT_DIR:a}
    fi
  fi

  # 0x1E and 0x1F are gitstatusd protocol separators. A directory name containing them cannot be
  # sent as a well-formed request, so report it as not a repository without contacting gitstatusd.
  if [[ $dir != (|:)/* || $dir == *[$'\x1e\x1f']* ]]; then
    typeset -g VCS_STATUS_RESULT=norepo-sync
    _gitstatus_clear$fsuf
    return 0
  fi

  local -i req_fd=${(P)${:-_GITSTATUS_REQ_FD_$name}}
  local req_id=$EPOCHREALTIME
  print -rnu $req_fd -- $req_id' '$callback$'\x1f'$dir$'\x1f'$no_diff$'\x1e' || return

  (( ++_GITSTATUS_NUM_INFLIGHT_$name ))

  if (( timeout == 0 )); then
    typeset -g VCS_STATUS_RESULT=tout
    _gitstatus_clear$fsuf
  else
    while true; do
      _gitstatus_process_response$fsuf $name $timeout $req_id || return
      [[ $VCS_STATUS_RESULT == *-async ]] || break
    done
  fi

  [[ $VCS_STATUS_RESULT != tout || -n $callback ]]
}

# If the last call to gitstatus_query timed out (VCS_STATUS_RESULT=tout), wait for the callback
# to be called. Otherwise do nothing.
#
# Usage: gitstatus_process_results [OPTION]... NAME
#
#   -t FLOAT  Timeout in seconds. Negative value means infinity. Will block for at most this long.
#
# Returns an error only when invoked with incorrect arguments and when gitstatusd isn't running or
# broken.
#
# If a callback gets called, VCS_STATUS_* parameters are set as in gitstatus_query.
# VCS_STATUS_RESULT is either norepo-async or ok-async.
function gitstatus_process_results"${1:-}"() {
  emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent

  local fsuf=${${(%):-%N}#gitstatus_process_results}

  local opt OPTARG
  local -i OPTIND
  local -F timeout=-1
  while getopts ":t:" opt; do
    case $opt in
      t)
        if [[ $OPTARG != (|+|-)<->(|.<->)(|[eE](|-|+)<->) ]]; then
          print -ru2 -- "gitstatus_process_results: invalid -t argument: $OPTARG"
          return 1
        fi
        timeout=OPTARG
      ;;
      \?) print -ru2 -- "gitstatus_process_results: invalid option: $OPTARG"           ; return 1;;
      :)  print -ru2 -- "gitstatus_process_results: missing required argument: $OPTARG"; return 1;;
      *)  print -ru2 -- "gitstatus_process_results: invalid option: $opt"              ; return 1;;
    esac
  done

  if (( OPTIND != ARGC )); then
    print -ru2 -- "gitstatus_process_results: exactly one positional argument is required"
    return 1
  fi

  local name=$*[OPTIND]
  if [[ $name != [[:IDENT:]]## ]]; then
    print -ru2 -- "gitstatus_process_results: invalid positional argument: $name"
    return 1
  fi

  (( _GITSTATUS_STATE_$name == 2 )) || return

  while (( _GITSTATUS_NUM_INFLIGHT_$name )); do
    _gitstatus_process_response$fsuf $name $timeout '' || return
    [[ $VCS_STATUS_RESULT == *-async ]] || break
  done

  return 0
}

function _gitstatus_clear"${1:-}"() {
  unset VCS_STATUS_{WORKDIR,COMMIT,LOCAL_BRANCH,REMOTE_BRANCH,REMOTE_NAME,REMOTE_URL,ACTION,INDEX_SIZE,NUM_STAGED,NUM_UNSTAGED,NUM_CONFLICTED,NUM_UNTRACKED,HAS_STAGED,HAS_UNSTAGED,HAS_CONFLICTED,HAS_UNTRACKED,COMMITS_AHEAD,COMMITS_BEHIND,STASHES,TAG,NUM_UNSTAGED_DELETED,NUM_STAGED_NEW,NUM_STAGED_DELETED,PUSH_REMOTE_NAME,PUSH_REMOTE_URL,PUSH_COMMITS_AHEAD,PUSH_COMMITS_BEHIND,NUM_SKIP_WORKTREE,NUM_ASSUME_UNCHANGED}
}

function _gitstatus_process_response"${1:-}"() {
  local name=$1 timeout req_id=$3 buf
  local -i resp_fd=_GITSTATUS_RESP_FD_$name
  local -i dirty_max_index_size=_GITSTATUS_DIRTY_MAX_INDEX_SIZE_$name

  (( $2 >= 0 )) && timeout=-t$2 && [[ -t $resp_fd ]]
  sysread $timeout -i $resp_fd 'buf[$#buf+1]' || {
    if (( $? == 4 )); then
      if [[ -n $req_id ]]; then
        typeset -g VCS_STATUS_RESULT=tout
        _gitstatus_clear$fsuf
      fi
      return 0
    else
      gitstatus_stop$fsuf $name
      return 1
    fi
  }
  while [[ $buf != *$'\x1e' ]]; do
    if ! sysread -i $resp_fd 'buf[$#buf+1]'; then
      gitstatus_stop$fsuf $name
      return 1
    fi
  done

  local s
  for s in ${(ps:\x1e:)buf}; do
    local -a resp=("${(@ps:\x1f:)s}")
    if (( resp[2] )); then
      if [[ $resp[1] == $req_id' '* ]]; then
        typeset -g VCS_STATUS_RESULT=ok-sync
      else
        typeset -g VCS_STATUS_RESULT=ok-async
      fi
      for VCS_STATUS_WORKDIR              \
          VCS_STATUS_COMMIT               \
          VCS_STATUS_LOCAL_BRANCH         \
          VCS_STATUS_REMOTE_BRANCH        \
          VCS_STATUS_REMOTE_NAME          \
          VCS_STATUS_REMOTE_URL           \
          VCS_STATUS_ACTION               \
          VCS_STATUS_INDEX_SIZE           \
          VCS_STATUS_NUM_STAGED           \
          VCS_STATUS_NUM_UNSTAGED         \
          VCS_STATUS_NUM_CONFLICTED       \
          VCS_STATUS_NUM_UNTRACKED        \
          VCS_STATUS_COMMITS_AHEAD        \
          VCS_STATUS_COMMITS_BEHIND       \
          VCS_STATUS_STASHES              \
          VCS_STATUS_TAG                  \
          VCS_STATUS_NUM_UNSTAGED_DELETED \
          VCS_STATUS_NUM_STAGED_NEW       \
          VCS_STATUS_NUM_STAGED_DELETED   \
          VCS_STATUS_PUSH_REMOTE_NAME     \
          VCS_STATUS_PUSH_REMOTE_URL      \
          VCS_STATUS_PUSH_COMMITS_AHEAD   \
          VCS_STATUS_PUSH_COMMITS_BEHIND  \
          VCS_STATUS_NUM_SKIP_WORKTREE    \
          VCS_STATUS_NUM_ASSUME_UNCHANGED \
          VCS_STATUS_COMMIT_ENCODING      \
          VCS_STATUS_COMMIT_SUMMARY in "${(@)resp[3,29]}"; do
      done
      typeset -gi VCS_STATUS_{INDEX_SIZE,NUM_STAGED,NUM_UNSTAGED,NUM_CONFLICTED,NUM_UNTRACKED,COMMITS_AHEAD,COMMITS_BEHIND,STASHES,NUM_UNSTAGED_DELETED,NUM_STAGED_NEW,NUM_STAGED_DELETED,PUSH_COMMITS_AHEAD,PUSH_COMMITS_BEHIND,NUM_SKIP_WORKTREE,NUM_ASSUME_UNCHANGED}
      typeset -gi VCS_STATUS_HAS_STAGED=$((VCS_STATUS_NUM_STAGED > 0))
      if (( dirty_max_index_size >= 0 && VCS_STATUS_INDEX_SIZE > dirty_max_index_size )); then
        typeset -gi                    \
          VCS_STATUS_HAS_UNSTAGED=-1   \
          VCS_STATUS_HAS_CONFLICTED=-1 \
          VCS_STATUS_HAS_UNTRACKED=-1
      else
        typeset -gi                                                    \
          VCS_STATUS_HAS_UNSTAGED=$((VCS_STATUS_NUM_UNSTAGED > 0))     \
          VCS_STATUS_HAS_CONFLICTED=$((VCS_STATUS_NUM_CONFLICTED > 0)) \
          VCS_STATUS_HAS_UNTRACKED=$((VCS_STATUS_NUM_UNTRACKED > 0))
      fi
    else
      if [[ $resp[1] == $req_id' '* ]]; then
        typeset -g VCS_STATUS_RESULT=norepo-sync
      else
        typeset -g VCS_STATUS_RESULT=norepo-async
      fi
      _gitstatus_clear$fsuf
    fi
    (( --_GITSTATUS_NUM_INFLIGHT_$name ))
    [[ $VCS_STATUS_RESULT == *-async ]] && emulate zsh -c "${resp[1]#* }"
  done

  return 0
}

# Usage: _gitstatus_spawn GIT-ARG...
#
# Starts git in the background and sets REPLY to the file descriptor to read its output from.
function _gitstatus_spawn"${1:-}"() {
  local -i fd
  # The first line of the output is the pid of git; _gitstatus_slurp needs it to kill a git that
  # hangs. Git and whatever it starts must not hold the pipe to the client.
  {
    exec {fd}< <(print -r -- $sysparams[pid]; command git --no-pager "$@" </dev/null {pipe_fd}>&-)
  } always {
    # A fork that fails, e.g. at the limit of processes, would otherwise end the daemon.
    TRY_BLOCK_ERROR=0
  }
  (( fd )) && fds+=$fd || spawn_failed=1
  REPLY=$fd
}

# Usage: _gitstatus_slurp FD [MAX-BYTES]
#
# Reads the output of the command started by _gitstatus_spawn into REPLY. Fails, having killed
# the command, if the output isn't complete by $deadline.
function _gitstatus_slurp"${1:-}"() {
  local -i fd=$1 size
  local -a parts
  local buf
  REPLY=
  (( fd )) || return
  while (( $# == 1 || size < ${2:-0} )); do
    sysread -t $(( deadline > EPOCHREALTIME ? deadline - EPOCHREALTIME : 0 )) -i $fd buf
    case $? in
      0) parts+=("$buf"); size+=$#buf;;
      5) break;;
      *)
        buf=${(j::)parts}
        [[ $buf == <1->$'\n'* ]] && kill -- ${buf%%$'\n'*}
        return 1
      ;;
    esac
  done
  REPLY=${${(j::)parts}#*$'\n'}
}

# Starts the command that describes the branch $head and the refs it's likely to be compared
# with, so that their commits don't take another command.
function _gitstatus_spawn_branch"${1:-}"() {
  local -a also=(${(0)ref_guess[$gitdir/$head]})
  # Nothing is known yet. The upstream is usually the branch of the same name on a remote.
  (( $#also )) || also=("refs/remotes/*/${head#refs/heads/}")
  _gitstatus_spawn$fsuf $git $branch_cmd $head $also
}

# Sets REPLY to the first line of the given file. Fails if there isn't one.
function _gitstatus_read_line"${1:-}"() {
  local -i fd
  REPLY=
  # Not -e: opening a fifo would hang.
  [[ -f $1 && -r $1 ]] && sysopen -r -u fd -- $1 || return
  sysread -s 1024 -i $fd REPLY
  exec {fd}<&-
  REPLY=${REPLY%%$'\n'*}
  [[ -n $REPLY ]]
}

# Sets REPLY to the number of entries in the given index file.
function _gitstatus_index_size"${1:-}"() {
  emulate -L zsh -o no_multibyte
  local -i fd
  local buf c
  REPLY=0
  [[ -f $1 && -r $1 ]] && sysopen -r -u fd -- $1 || return 0
  sysread -s 12 -i $fd buf
  exec {fd}<&-
  [[ $buf == DIRC???????? ]] || return 0
  for c in ${(s::)buf[9,12]}; do
    (( REPLY = REPLY << 8 | #c ))
  done
}

# Usage: _gitstatus_git_status ID DIR NO_DIFF
#
# Writes a response in gitstatusd format to $pipe_fd. Fails without writing anything if DIR isn't
# in a repository that gitstatusd would report.
#
# Everything comes from git plumbing with explicit options, so that user's git config can change
# only what it changes in gitstatusd.
function _gitstatus_git_status"${1:-}"() {
  [[ $# == 3 && $2 == (|:)/* && $3 == [01] ]] || return
  local id=$1 dir=$2 REPLY r
  local -i no_diff=$3 skip_diff=$3
  # A repository can contain a directory that looks like a bare repository with its own config.
  # Git doesn't use such directories with this option, unlike directories within .git.
  local -a at=(-c safe.bareRepository=explicit)

  if [[ $dir == :* ]]; then
    # GIT_DIR is set. Like libgit2, take the parent directory for the work tree unless
    # core.worktree says otherwise.
    dir=${dir#:}
    at=(--git-dir=$dir)
    dir=$dir:h
  else
    # Before 2.45 git with safe.bareRepository=explicit rejects directories within .git.
    dir=${dir%%/.git(|/*)}
  fi

  _gitstatus_spawn$fsuf $at -C $dir rev-parse --absolute-git-dir --is-bare-repository --show-toplevel
  local -i fd_repo=$REPLY
  # Don't wait for git to say where the repository is: start everything with a guess and fail,
  # to be called again without one, if git says otherwise. The guess is the last answer for this
  # directory or, the first time, the nearest .git directory.
  local repo=$repo_of[$2]
  if [[ $repo == $'\0' ]]; then
    repo=
  elif [[ -z $repo && $2 != :* ]]; then
    r=$dir
    while [[ $r == /* && ! -e $r/.git ]]; do
      r=${r%/*}
    done
    [[ -d $r/.git && ! -L $r/.git ]] && repo=$r:A/.git$'\n'false$'\n'${${r:A}:-/}$'\n'
  fi
  # Git refuses repositories of other users when it looks for one, not when it's told where
  # one is, and a command started with a guess must not run hooks from their config.
  if [[ -n $repo && -O ${repo%%$'\n'*} && -O ${${repo%$'\n'}##*$'\n'} ]]; then
    guessed=1
  else
    _gitstatus_slurp$fsuf $fd_repo || return
    repo=$REPLY fd_repo=0
  fi
  # A different number of lines means a path with a newline in it.
  local -a info=("${(@f)repo%$'\n'}")
  local gitdir=$info[1] workdir=$info[3]
  # gitstatusd doesn't report bare repositories.
  [[ $#info == 3 && $info[2] == false && $gitdir == /* && -d $gitdir ]] || return
  [[ $workdir == /* && -d $workdir ]] || return
  # Git before 2.38 doesn't know safe.bareRepository. What it guards against is a git dir that
  # the directory itself is in.
  [[ $2 == :* || $dir:A/ != $gitdir:A/* ]] || return
  local -a git=(--git-dir=$gitdir --work-tree=$workdir -C $workdir)

  local -i index_size
  if (( ! no_diff )); then
    _gitstatus_index_size$fsuf $gitdir/index
    index_size=$REPLY
    # With core.splitIndex most entries are in a shared index. Old shared indexes stay around,
    # so git has to say which one is in use.
    local -a shared=($gitdir/sharedindex.*(N[1]))
    if (( $#shared )); then
      _gitstatus_spawn$fsuf $git rev-parse --path-format=absolute --shared-index-path
      _gitstatus_slurp$fsuf $REPLY
      # Counts the entries replaced since the split twice, which is fine for a threshold.
      _gitstatus_index_size$fsuf ${REPLY%$'\n'}
      index_size+=$REPLY
    fi
    (( limit[m] >= 0 && index_size > limit[m] )) && skip_diff=1
  fi

  local -i fd_status fd_head fd_branch fd_stash fd_tag fd_config fd_commit fd_refs fd_staged
  local -i fd_ab fd_push_ab

  if (( ! skip_diff )); then
    # --branch is here only for its header, which tells a clean repository from a failed git.
    # v1 and not v2: its records are several times shorter, which matters with many changes.
    local -a st=(status --porcelain=v1 -z --branch --no-ahead-behind --no-renames
                 --ignore-submodules=dirty)
    if (( recurse_untracked )); then
      st+=(--untracked-files=all)
    elif (( ignore_show_untracked )); then
      st+=(--untracked-files=normal)
    fi
    _gitstatus_spawn$fsuf $git $st
    fd_status=$REPLY
  fi

  # HEAD is a plain file unless the repository uses reftable, in which case it's a stub.
  local head oid
  if [[ -d $gitdir/reftable || -L $gitdir/HEAD ]] ||
     ! _gitstatus_read_line$fsuf $gitdir/HEAD ||
     [[ $REPLY != (ref: refs/?*|[0-9a-f](#c40)|[0-9a-f](#c64)) ]]; then
    # This also lists REVERT_HEAD and CHERRY_PICK_HEAD, which aren't files with reftable.
    _gitstatus_spawn$fsuf $git for-each-ref --include-root-refs --exclude=refs \
      --format='%(refname)%00%(objectname)%00%(symref)'
    fd_head=$REPLY
  elif [[ $REPLY == 'ref: '* ]]; then
    head=${REPLY#ref: }
  else
    oid=$REPLY
  fi

  # Ahead/behind and the like are computed here and not by `git status` or %(upstream:track)
  # because they walk the history on every call, which is slow on branches far from upstream.
  local -a branch_cmd=(for-each-ref
    --format='%(refname)%00%(objectname)%00%(upstream)%00%(upstream:remotename)%00%(upstream:remoteref)')
  if [[ $head == refs/heads/* ]]; then
    _gitstatus_spawn_branch$fsuf
    fd_branch=$REPLY
  fi

  # Linked work trees keep branches and stashes in the main git dir.
  local common=$gitdir
  if _gitstatus_read_line$fsuf $gitdir/commondir; then
    [[ $REPLY == /* ]] && common=$REPLY || common=$gitdir/$REPLY
  fi

  # The commands below need commits that git hasn't reported yet. Refs that aren't packed can
  # be read right away; if git reports other commits later, what these print isn't used.
  (( $#ahead_behind > 1000 )) && ahead_behind=()
  local -a likely=("$head" "${(@0)ref_guess[$gitdir/$head]}")
  local early_oid=$oid early_range
  local -i fd_early_commit fd_early_ab
  for r in 1 2; do
    [[ -n $likely[r] ]] && _gitstatus_read_line$fsuf $common/$likely[r] &&
      [[ $REPLY == ([0-9a-f](#c40)|[0-9a-f](#c64)) ]] && likely[r]=$REPLY || likely[r]=
  done
  : ${early_oid:=$likely[1]}
  if [[ -n $early_oid ]] && (( ! $+commit_summary[$early_oid] )); then
    # Not `git log`: its output depends on log.showSignature and friends.
    _gitstatus_spawn$fsuf $git cat-file commit $early_oid
    fd_early_commit=$REPLY
  fi
  if [[ -n $early_oid && -n $likely[2] && $likely[2] != $early_oid ]]; then
    early_range=$early_oid...$likely[2]
    if (( ! $+ahead_behind[$early_range] )); then
      _gitstatus_spawn$fsuf $git rev-list --count --left-right $early_range --
      fd_early_ab=$REPLY
    fi
  fi

  # Without reftable, no log of refs/stash means no stashes.
  if [[ -d $common/reftable || -e $common/logs/refs/stash ]]; then
    _gitstatus_spawn$fsuf $git rev-list --walk-reflogs --count refs/stash --
    fd_stash=$REPLY
  fi
  # Fast when HEAD has no tags, unlike `for-each-ref --points-at`, which reads every tag.
  _gitstatus_spawn$fsuf $git describe --exact-match --tags HEAD
  fd_tag=$REPLY
  _gitstatus_spawn$fsuf $git config -z --get-regexp \
    '^(url\..*\.insteadof|remote\.(pushdefault|.*\.(push)?url)|branch\..*\.pushremote|bash\.show(dirtystate|untrackedfiles)|status\.showuntrackedfiles)$'
  fd_config=$REPLY

  if (( guessed )); then
    _gitstatus_slurp$fsuf $fd_repo && [[ $REPLY == "$repo" ]] || return
  fi

  local -a roots
  if (( fd_head )); then
    _gitstatus_slurp$fsuf $fd_head
    for r in "${(@f)REPLY}"; do
      local -a f=("${(@0)r}")
      roots+=("$f[1]")
      [[ $f[1] == HEAD ]] && oid=$f[2] head=$f[3]
    done
    if [[ -z $oid ]]; then
      # Unborn branch, or git older than 2.45.
      _gitstatus_spawn$fsuf $git symbolic-ref -q HEAD
      _gitstatus_slurp$fsuf $REPLY
      head=${REPLY%$'\n'}
    fi
    if [[ $head == refs/heads/* ]]; then
      _gitstatus_spawn_branch$fsuf
      fd_branch=$REPLY
    fi
  fi

  local branch upstream remote_name remote_branch
  local -A ref_oid
  if (( fd_branch )); then
    branch=${head#refs/heads/}
    _gitstatus_slurp$fsuf $fd_branch
    for r in "${(@f)REPLY}"; do
      local -a f=("${(@0)r}")
      ref_oid[$f[1]]=$f[2]
      # The pattern also matches refs/heads/$branch/*.
      [[ $f[1] == $head ]] || continue
      oid=$f[2] upstream=$f[3] remote_name=$f[4] remote_branch=${f[5]#refs/heads/}
    done
  fi

  _gitstatus_slurp$fsuf $fd_config
  local -A url pushurl insteadof
  local key val push_name
  local -i hide_dirty hide_untracked
  for r in "${(@0)REPLY}"; do
    key=${r%%$'\n'*} val=
    [[ $r == *$'\n'* ]] && val=${r#*$'\n'}
    case $key in
      url.*.insteadof)     insteadof[$val]=${${key#url.}%.insteadof};;
      remote.pushdefault)  : ${push_name:=$val};;
      remote.*.url)        url[${${key#remote.}%.url}]=$val;;
      remote.*.pushurl)    pushurl[${${key#remote.}%.pushurl}]=$val;;
      branch.*.pushremote) [[ $key == "branch.$branch.pushremote" ]] && push_name=$val;;
      *)
        [[ ${(L)val} == (false|no|off|0) && $r == *$'\n'* ]] || continue
        case $key in
          bash.showdirtystate)        (( ignore_bash_dirty ))     || hide_dirty=1;;
          bash.showuntrackedfiles)    (( ignore_bash_untracked )) || hide_untracked=1;;
          status.showuntrackedfiles)  (( ignore_show_untracked )) || hide_untracked=1;;
        esac
      ;;
    esac
  done

  # Like gitstatusd, report a push remote only when it's configured explicitly, and compare with
  # the branch of the same name there whatever push.default is.
  local push=${push_name:+refs/remotes/$push_name/$branch}
  [[ -n $oid && -n $branch ]] || push=
  [[ -n $oid ]] || upstream=
  local guess=$upstream$'\0'$push
  local -i missing
  [[ -n $upstream ]] && (( ! $+ref_oid[$upstream] )) && missing=1
  [[ -n $push ]]     && (( ! $+ref_oid[$push] ))     && missing=1
  # A ref that is missing from the answer to the same question as the last time doesn't exist.
  if (( missing )) && [[ $guess != "$ref_guess[$gitdir/$head]" ]]; then
    _gitstatus_spawn$fsuf $git $branch_cmd $upstream $push
    fd_refs=$REPLY
  fi
  if [[ -n $oid ]] && (( ! $+commit_summary[$oid] )); then
    if [[ $oid == "$early_oid" ]]; then
      fd_commit=$fd_early_commit
    else
      _gitstatus_spawn$fsuf $git cat-file commit $oid
      fd_commit=$REPLY
    fi
  fi
  if (( skip_diff && ! no_diff )) && [[ -n $oid ]]; then
    # The index is too large to compare with the work tree. Comparing it with HEAD is cheap.
    _gitstatus_spawn$fsuf $git diff-index --cached --no-renames --name-status -z \
      --ignore-submodules=dirty $oid
    fd_staged=$REPLY
  fi

  if (( fd_refs )); then
    _gitstatus_slurp$fsuf $fd_refs
    for r in "${(@f)REPLY}"; do
      local -a f=("${(@0)r}")
      ref_oid[$f[1]]=$f[2]
    done
  fi
  local upstream_oid=${upstream:+$ref_oid[$upstream]} push_oid=${push:+$ref_oid[$push]}
  # The upstream is configured but the branch it names is gone.
  [[ -n $upstream_oid ]] || remote_name= remote_branch=
  [[ -n $push_oid ]]     || push_name=

  local -i ahead behind push_ahead push_behind
  local range=$oid...$upstream_oid push_range=$oid...$push_oid
  if [[ -n $upstream_oid && $upstream_oid != $oid ]] && (( ! $+ahead_behind[$range] )); then
    if [[ $range == "$early_range" ]]; then
      fd_ab=$fd_early_ab
    else
      _gitstatus_spawn$fsuf $git rev-list --count --left-right $range --
      fd_ab=$REPLY
    fi
  fi
  if [[ -n $push_oid && $push_oid != $oid && $push_range != $range ]] &&
     (( ! $+ahead_behind[$push_range] )); then
    _gitstatus_spawn$fsuf $git rev-list --count --left-right $push_range --
    fd_push_ab=$REPLY
  fi
  if (( fd_ab )); then
    _gitstatus_slurp$fsuf $fd_ab && [[ $REPLY == <->$'\t'<->$'\n' ]] && ahead_behind[$range]=$REPLY
  fi
  if (( fd_push_ab )); then
    _gitstatus_slurp$fsuf $fd_push_ab && [[ $REPLY == <->$'\t'<->$'\n' ]] &&
      ahead_behind[$push_range]=$REPLY
  fi
  if (( $+ahead_behind[$range] )); then
    ahead=${ahead_behind[$range]%$'\t'*} behind=${ahead_behind[$range]#*$'\t'}
  fi
  if (( $+ahead_behind[$push_range] )); then
    push_ahead=${ahead_behind[$push_range]%$'\t'*} push_behind=${ahead_behind[$push_range]#*$'\t'}
  fi

  if (( fd_commit )); then
    # The summary is at most 256 bytes; don't read a huge message to produce it.
    _gitstatus_slurp$fsuf $fd_commit 65536
    (( $#commit_summary > 1000 )) && commit_summary=() commit_encoding=()
    commit_summary[$oid]= commit_encoding[$oid]=
    if [[ $REPLY == *$'\n\n'* ]]; then
      local headers=$'\n'${REPLY%%$'\n\n'*}
      [[ $headers == *$'\nencoding '* ]] &&
        commit_encoding[$oid]=${${headers##*$'\nencoding '}%%$'\n'*}
      # Like git_commit_summary() in gitstatusd's libgit2: the text up to the first empty line
      # with whitespace around line breaks squashed.
      local -a words
      for r in "${(@f)${${${REPLY#*$'\n\n'}##$'\n'##}[1,4096]}%%$'\n\n'*}"; do
        r=${${r##[[:space:]]##}%%[[:space:]]##}
        [[ -n $r ]] && words+=("$r")
      done
      commit_summary[$oid]=${${(j: :)words}[1,256]}
    fi
  fi

  local -a codes
  if (( fd_status )); then
    _gitstatus_slurp$fsuf $fd_status || return
    # Without the header git has failed, e.g. on a corrupt index.
    [[ $REPLY == '## '* ]] || return
    codes=("${(@M)${(@0)REPLY}#??}")
  fi
  local unmerged='(DD|AU|UD|UA|DU|AA|UU)'
  local -i conflicted=${#${(@M)codes:#$~unmerged}}
  local -i untracked=${#${(@M)codes:#\?\?}}
  codes=("${(@)codes:#($~unmerged|\?\?|\#\#)}")
  local -i staged=${#${(@M)codes:#[^ ]?}}
  local -i unstaged=${#${(@M)codes:#?[^ ]}}
  local -i staged_new=${#${(@M)codes:#A?}}
  local -i staged_deleted=${#${(@M)codes:#D?}}
  local -i unstaged_deleted=${#${(@M)codes:#?D}}

  if (( fd_staged )); then
    _gitstatus_slurp$fsuf $fd_staged
    local s
    for s r in "${(@0)REPLY}"; do
      case $s in
        U)  (( ++conflicted ));;
        A)  (( ++staged, ++staged_new ));;
        D)  (( ++staged, ++staged_deleted ));;
        ?)  (( ++staged ));;
      esac
    done
  elif (( skip_diff && ! no_diff )); then
    # Unborn branch: everything in the index is new.
    staged=index_size staged_new=index_size
  fi

  local -A lim=("${(@kv)limit}")
  (( hide_dirty ))     && lim[s]=0 lim[u]=0 lim[c]=0
  (( hide_untracked )) && lim[d]=0
  (( lim[s] >= 0 && staged           > lim[s] )) && staged=lim[s]
  (( lim[s] >= 0 && staged_new       > lim[s] )) && staged_new=lim[s]
  (( lim[s] >= 0 && staged_deleted   > lim[s] )) && staged_deleted=lim[s]
  (( lim[u] >= 0 && unstaged         > lim[u] )) && unstaged=lim[u]
  (( lim[u] >= 0 && unstaged_deleted > lim[u] )) && unstaged_deleted=lim[u]
  (( lim[c] >= 0 && conflicted       > lim[c] )) && conflicted=lim[c]
  (( lim[d] >= 0 && untracked        > lim[d] )) && untracked=lim[d]

  # Same names and precedence as git_repository_state() in libgit2.
  local action next last
  if [[ -d $gitdir/rebase-merge ]]; then
    [[ -e $gitdir/rebase-merge/interactive ]] && action=rebase-i || action=rebase-m
    next=$gitdir/rebase-merge/msgnum last=$gitdir/rebase-merge/end
  elif [[ -d $gitdir/rebase-apply ]]; then
    if [[ -e $gitdir/rebase-apply/rebasing ]]; then
      action=rebase
    elif [[ -e $gitdir/rebase-apply/applying ]]; then
      action=am
    else
      action=am/rebase
    fi
    next=$gitdir/rebase-apply/next last=$gitdir/rebase-apply/last
  elif [[ -e $gitdir/MERGE_HEAD ]]; then
    action=merge
  elif [[ -e $gitdir/REVERT_HEAD ]] || (( $roots[(Ie)REVERT_HEAD] )); then
    [[ -e $gitdir/sequencer/todo ]] && action=revert-seq || action=revert
  elif [[ -e $gitdir/CHERRY_PICK_HEAD ]] || (( $roots[(Ie)CHERRY_PICK_HEAD] )); then
    [[ -e $gitdir/sequencer/todo ]] && action=cherry-seq || action=cherry
  elif [[ -e $gitdir/BISECT_LOG ]]; then
    action=bisect
  fi
  if [[ -n $next ]] && _gitstatus_read_line$fsuf $next; then
    next=${${REPLY##[[:space:]]##}%%[[:space:]]*}
    if [[ -n $next ]] && _gitstatus_read_line$fsuf $last; then
      last=${${REPLY##[[:space:]]##}%%[[:space:]]*}
      [[ -n $last ]] && action+=" $next/$last"
    fi
  fi

  _gitstatus_slurp$fsuf $fd_stash
  local -i stashes=${REPLY%$'\n'}

  _gitstatus_slurp$fsuf $fd_tag
  local tag
  if [[ -n $REPLY ]]; then
    # gitstatusd reports the last tag in alphabetical order, `git describe` doesn't. Finding it
    # takes reading every tag (14 ms with the 956 tags of Linux), so keep it until tags change.
    local -a mtime
    local key="$oid $REPLY"
    for r in $common/packed-refs $common/refs/tags; do
      zstat -A mtime -F %s.%N +mtime -- $r 2>/dev/null && key+=" $mtime"
    done
    # zsh before 5.6 has no %N, and whole seconds can't tell two changes apart.
    if [[ $key == *%N* ]] || (( ! $+tag_of[$key] )); then
      _gitstatus_spawn$fsuf $git for-each-ref --points-at=HEAD --sort=-refname --count=1 \
        --format='%(refname:lstrip=2)' refs/tags
      _gitstatus_slurp$fsuf $REPLY || return
      (( $#tag_of > 1000 )) && tag_of=()
      tag_of[$key]=${REPLY%$'\n'}
    fi
    tag=$tag_of[$key]
  fi

  # url.<base>.insteadOf: the longest matching prefix wins.
  local remote_url=$url[$remote_name] push_url=${pushurl[$push_name]-$url[$push_name]} best
  for r in remote_url push_url; do
    best=
    for key in ${(k)insteadof}; do
      [[ ${(P)r} == ${(b)key}* ]] && (( $#key > $#best )) && best=$key
    done
    [[ -n $best ]] && : ${(P)r::=$insteadof[$best]${${(P)r}#${(b)best}}}
  done

  local -a resp=(
    "$id" 1 "$workdir" "$oid" "$branch" "$remote_branch" "$remote_name" "$remote_url"
    "$action" $index_size $staged $unstaged $conflicted $untracked $ahead $behind $stashes "$tag"
    $unstaged_deleted $staged_new $staged_deleted
    "$push_name" "$push_url" $push_ahead $push_behind
    # shortcut: skip-worktree and assume-unchanged counts are always 0; getting them takes
    # `git ls-files -v` over the whole index on every query (85-98 ms with 70-100k files).
    0 0
    "$commit_encoding[$oid]" "$commit_summary[$oid]")
  # Without one of the commands the answer would be wrong, not just incomplete.
  (( spawn_failed )) && return 1
  (( $#repo_of > 1000 )) && repo_of=()
  (( $#ref_guess > 1000 )) && ref_guess=()
  repo_of[$2]=$repo
  [[ -n $branch ]] && ref_guess[$gitdir/$head]=$guess
  # Like gitstatusd, don't let control characters from the repository reach the terminal.
  print -rnu $pipe_fd -- "${(pj:\x1f:)${(@)resp//[$'\0'-$'\x1f\x7f']/?}}"$'\x1e'
}

# Usage: _gitstatus_git_query ID DIR NO_DIFF
function _gitstatus_git_query"${1:-}"() {
  local -a fds
  # shortcut: a fixed time limit (a guess) so that a git that hangs, e.g. in an fsmonitor hook,
  # doesn't block the queries that follow; make it an option if real repositories need longer.
  local -F deadline=$(( EPOCHREALTIME + 10 ))
  {
    local -i guessed spawn_failed
    _gitstatus_git_status$fsuf "$@" && return
    if (( guessed )); then
      # The guess was wrong, or git has failed. Don't guess here again until git has answered.
      repo_of[$2]=$'\0'
      _gitstatus_git_query$fsuf "$@"
    else
      print -rnu $pipe_fd -- "$1"$'\x1f0\x1e'
    fi
  } always {
    local -i fd
    for fd in $fds; do
      exec {fd}<&-
    done
  }
}

# Answers requests in gitstatusd protocol by running git.
function _gitstatus_backend_git"${1:-}"() {
  # `emulate zsh` in the caller doesn't reset ksh_zero_subscript.
  setopt extended_glob no_ksh_zero_subscript
  local IFS=$' \t\n\0'

  # Flags of gitstatusd: limits on the reported counts, the largest index to scan, whether to
  # look inside untracked directories, and which config options not to honor.
  local -A limit=(s 1 u 1 c 1 d 1 m -1)
  local -i i recurse_untracked=$args[(Ie)-e] ignore_show_untracked=$args[(Ie)-U]
  local -i ignore_bash_untracked=$args[(Ie)-W] ignore_bash_dirty=$args[(Ie)-D]
  for ((i = 1; i < $#args; ++i)); do
    [[ $args[i] == -[sucdm] ]] && limit[${args[i]#-}]=$args[i+1]
  done

  # The shell that has started the daemon may have GIT_DIR and the like exported. They would
  # point every command at the wrong repo.
  unset -- ${(f)"$(command git rev-parse --local-env-vars)"} 2>/dev/null
  # Don't take locks, don't ask for credentials, don't fetch missing objects from a promisor
  # remote, and don't translate anything we parse.
  export GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 GIT_NO_LAZY_FETCH=1 LC_ALL=C

  # Keyed by commit and by "commit...commit". Both are emptied when they grow large.
  local -A commit_summary commit_encoding ahead_behind
  # What a directory resolved to and which refs a branch was compared with the last time. These
  # are guesses that let a query start everything at once; git's answers decide.
  local -A repo_of ref_guess
  # The tag to report, keyed by the commit, what `git describe` says and when tags have changed.
  local -A tag_of
  zmodload -F zsh/stat b:zstat

  local buf
  while true; do
    [[ -t 0 ]]  # https://www.zsh.org/mla/workers/2020/msg00207.html
    sysread 'buf[$#buf+1]' || return
    while [[ $buf == *$'\x1e'* ]]; do
      _gitstatus_git_query$fsuf "${(@ps:\x1f:)${buf%%$'\x1e'*}}"
      buf=${buf#*$'\x1e'}
    done
  done
}

function _gitstatus_daemon"${1:-}"() {
  local -i pipe_fd
  exec 0<&- {pipe_fd}>&1 1>>$daemon_log 2>&1 || return
  local pgid=$sysparams[pid]
  [[ $pgid == <1-> ]] || return
  builtin cd -q /     || return

  {
    {
      trap '' PIPE

      command mkfifo -- $file_prefix.fifo   || return
      print -rnu $pipe_fd -- ${(l:20:)pgid} || return
      exec <$file_prefix.fifo               || return
      zf_rm -- $file_prefix.fifo            || return

      _gitstatus_backend_git$fsuf
    } always {
      local -i ret=$?
      zf_rm -f -- $file_prefix.lock $file_prefix.fifo
      kill -- -$pgid
    }
  } &!

  (( lock_fd == -1 )) && return

  {
    if zsystem flock -- $file_prefix.lock && command sleep 5 && [[ -e $file_prefix.lock ]]; then
      zf_rm -f -- $file_prefix.lock $file_prefix.fifo
      kill -- -$pgid
    fi
  } &!
}

# Starts gitstatusd in the background. Does nothing and succeeds if gitstatusd is already running.
#
# Usage: gitstatus_start [OPTION]... NAME
#
#   -t FLOAT  Fail the self-check on initialization if not getting a response from gitstatusd for
#             this this many seconds. Defaults to 5.
#
#   -s INT    Report at most this many staged changes; negative value means infinity.
#             Defaults to 1.
#
#   -u INT    Report at most this many unstaged changes; negative value means infinity.
#             Defaults to 1.
#
#   -c INT    Report at most this many conflicted changes; negative value means infinity.
#             Defaults to 1.
#
#   -d INT    Report at most this many untracked files; negative value means infinity.
#             Defaults to 1.
#
#   -m INT    Report -1 unstaged, untracked and conflicted if there are more than this many
#             files in the index. Negative value means infinity. Defaults to -1.
#
#   -e        Count files within untracked directories like `git status --untracked-files`.
#
#   -U        Unless this option is specified, report zero untracked files for repositories
#             with status.showUntrackedFiles = false.
#
#   -W        Unless this option is specified, report zero untracked files for repositories
#             with bash.showUntrackedFiles = false.
#
#   -D        Unless this option is specified, report zero staged, unstaged and conflicted
#             changes for repositories with bash.showDirtyState = false.
function gitstatus_start"${1:-}"() {
  emulate -L zsh -o no_aliases -o no_bg_nice -o extended_glob -o typeset_silent || return
  print -rnu2 || return

  local fsuf=${${(%):-%N}#gitstatus_start}

  local opt OPTARG
  local -i OPTIND
  local -F timeout=5
  local -i async=0
  local -a args=()
  local -i dirty_max_index_size=-1

  while getopts ":t:s:u:c:d:m:eaUWD" opt; do
    case $opt in
      a)  async=1;;
      +a) async=0;;
      t)
        if [[ $OPTARG != (|+)<->(|.<->)(|[eE](|-|+)<->) ]] || (( ${timeout::=OPTARG} <= 0 )); then
          print -ru2 -- "gitstatus_start: invalid -t argument: $OPTARG"
          return 1
        fi
      ;;
      s|u|c|d|m)
        if [[ $OPTARG != (|-|+)<-> ]]; then
          print -ru2 -- "gitstatus_start: invalid -$opt argument: $OPTARG"
          return 1
        fi
        args+=(-$opt $OPTARG)
        [[ $opt == m ]] && dirty_max_index_size=OPTARG
      ;;
      e|U|W|D)    args+=-$opt;;
      +(e|U|W|D)) args=(${(@)args:#-$opt});;
      \?) print -ru2 -- "gitstatus_start: invalid option: $OPTARG"           ; return 1;;
      :)  print -ru2 -- "gitstatus_start: missing required argument: $OPTARG"; return 1;;
      *)  print -ru2 -- "gitstatus_start: invalid option: $opt"              ; return 1;;
    esac
  done

  if (( OPTIND != ARGC )); then
    print -ru2 -- "gitstatus_start: exactly one positional argument is required"
    return 1
  fi

  local name=$*[OPTIND]
  if [[ $name != [[:IDENT:]]## ]]; then
    print -ru2 -- "gitstatus_start: invalid positional argument: $name"
    return 1
  fi

  local -i lock_fd resp_fd stderr_fd
  local file_prefix xtrace=/dev/null daemon_log=/dev/null culprit

  {
    if (( _GITSTATUS_STATE_$name )); then
      (( async )) && return
      (( _GITSTATUS_STATE_$name == 2 )) && return
      lock_fd=_GITSTATUS_LOCK_FD_$name
      resp_fd=_GITSTATUS_RESP_FD_$name
      xtrace=${(P)${:-GITSTATUS_XTRACE_$name}}
      daemon_log=${(P)${:-GITSTATUS_DAEMON_LOG_$name}}
      file_prefix=${(P)${:-_GITSTATUS_FILE_PREFIX_$name}}
    else
      typeset -gi _GITSTATUS_START_COUNTER
      local log_level=$GITSTATUS_LOG_LEVEL
      if [[ -n "$TMPDIR" && ( ( -d "$TMPDIR" && -w "$TMPDIR" ) || ! ( -d /tmp && -w /tmp ) ) ]]; then
        local tmpdir=$TMPDIR
      else
        local tmpdir=/tmp
      fi
      local file_prefix=${tmpdir:A}/gitstatus.$name.$EUID
      file_prefix+=.$sysparams[pid].$EPOCHSECONDS.$((++_GITSTATUS_START_COUNTER))
      (( GITSTATUS_ENABLE_LOGGING )) && : ${log_level:=INFO}
      if [[ -n $log_level ]]; then
        xtrace=$file_prefix.xtrace.log
        daemon_log=$file_prefix.daemon.log
      fi
      args+=(-v ${log_level:-FATAL})
      typeset -g GITSTATUS_XTRACE_$name=$xtrace
      typeset -g GITSTATUS_DAEMON_LOG_$name=$daemon_log
      typeset -g _GITSTATUS_FILE_PREFIX_$name=$file_prefix
      typeset -gi _GITSTATUS_CLIENT_PID_$name="sysparams[pid]"
      typeset -gi _GITSTATUS_DIRTY_MAX_INDEX_SIZE_$name=dirty_max_index_size
    fi

    () {
      if [[ $xtrace != /dev/null && -o no_xtrace ]]; then
        exec {stderr_fd}>&2 || return
        exec 2>>$xtrace     || return
        setopt xtrace
      fi

      setopt monitor || return

      if (( ! _GITSTATUS_STATE_$name )); then
        if [[ -r /proc/version && "$(</proc/version)" == *Microsoft* ]]; then
          lock_fd=-1
        else
          print -rn >$file_prefix.lock               || return
          zsystem flock -f lock_fd $file_prefix.lock || return
          [[ $lock_fd == <1-> ]]                     || return
        fi

        typeset -gi _GITSTATUS_LOCK_FD_$name=lock_fd

        if [[ $OSTYPE == cygwin* && -d /proc/self/fd ]]; then
          # Work around bugs in Cygwin 32-bit.
          #
          # This hangs:
          #
          #   emulate -L zsh
          #   () { exec {fd}< $1 } <(:)
          #   =true  # hangs here
          #
          # This hangs:
          #
          #   sysopen -r -u fd <(:)
          local -i fd
          exec {fd}< <(_gitstatus_daemon$fsuf)                       || return
          {
            [[ -r /proc/self/fd/$fd ]]                               || return
            sysopen -r -o cloexec -u resp_fd /proc/self/fd/$fd       || return
          } always {
            exec {fd} >&-                                            || return
          }
        else
          sysopen -r -o cloexec -u resp_fd <(_gitstatus_daemon$fsuf) || return
        fi

        typeset -gi GITSTATUS_DAEMON_PID_$name="${sysparams[procsubstpid]:--1}"

        [[ $resp_fd == <1-> ]] || return
        typeset -gi _GITSTATUS_RESP_FD_$name=resp_fd
        typeset -gi _GITSTATUS_STATE_$name=1
      fi

      if (( ! async )); then
        (( _GITSTATUS_CLIENT_PID_$name == sysparams[pid] )) || return

        local pgid
        while (( $#pgid < 20 )); do
          [[ -t $resp_fd ]]
          sysread -s $((20 - $#pgid)) -t $timeout -i $resp_fd 'pgid[$#pgid+1]' || return
        done
        [[ $pgid == ' '#<1-> ]] || return
        typeset -gi GITSTATUS_DAEMON_PID_$name=pgid

        sysopen -w -o cloexec -u req_fd -- $file_prefix.fifo || return
        [[ $req_fd == <1-> ]]                                || return
        typeset -gi _GITSTATUS_REQ_FD_$name=req_fd

        print -nru $req_fd -- $'}hello\x1f\x1e' || return
        local expected=$'}hello\x1f0\x1e' actual
        if (( $+functions[p10k] )) && [[ ! -t 1 && ! -t 0 ]]; then
          local -F deadline='EPOCHREALTIME + 4'
        else
          local -F deadline='1'
        fi
        while true; do
          [[ -t $resp_fd ]]
          sysread -s 1 -t $timeout -i $resp_fd actual || return
          [[ $expected == $actual* ]] && break
          if [[ $actual != $'\1' ]]; then
            [[ -t $resp_fd ]]
            while sysread -t $timeout -i $resp_fd 'actual[$#actual+1]'; do
              [[ -t $resp_fd ]]
            done
            culprit=$actual
            return 1
          fi
          (( EPOCHREALTIME < deadline )) && continue
          if (( deadline > 0 )); then
            deadline=0
            if (( stderr_fd )); then
              unsetopt xtrace
              exec 2>&$stderr_fd {stderr_fd}>&-
              stderr_fd=0
            fi
            if (( $+functions[p10k] )); then
              p10k clear-instant-prompt || return
            fi
            if [[ $name == POWERLEVEL9K ]]; then
              local label=powerlevel10k
            else
              local label=gitstatus
            fi
            if [[ -t 2 ]]; then
              local spinner=($'\b%3F-%f' $'\b%3F\\%f' $'\b%3F|%f' $'\b%3F/%f')
              print -Prnu2 -- "[%3F$label%f] fetching %2Fgitstatusd%f ..  "
            else
              local spinner=('.')
              print -rnu2 -- "[$label] fetching gitstatusd .."
            fi
          fi
          print -Prnu2 -- $spinner[1]
          spinner=($spinner[2,-1] $spinner[1])
        done

        if (( deadline == 0 )); then
          if [[ -t 2 ]]; then
            print -Pru2 -- $'\b[%2Fok%f]'
          else
            print -ru2 -- ' [ok]'
          fi
          if [[ $xtrace != /dev/null && -o no_xtrace ]]; then
            exec {stderr_fd}>&2 || return
            exec 2>>$xtrace     || return
            setopt xtrace
          fi
        fi

        while (( $#actual < $#expected )); do
          [[ -t $resp_fd ]]
          sysread -s $(($#expected - $#actual)) -t $timeout -i $resp_fd 'actual[$#actual+1]' || return
        done
        [[ $actual == $expected ]] || return

        function _gitstatus_process_response_$name-$fsuf() {
          emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent
          local pair=${${(%):-%N}#_gitstatus_process_response_}
          local name=${pair%%-*}
          local fsuf=${pair#*-}
          [[ $name == POWERLEVEL9K && $fsuf == _p9k_ ]] && eval $__p9k_intro_base
          if (( ARGC == 1 )); then
            _gitstatus_process_response$fsuf $name 0 ''
          else
            gitstatus_stop$fsuf $name
          fi
        }
        if ! zle -F $resp_fd _gitstatus_process_response_$name-$fsuf; then
          unfunction _gitstatus_process_response_$name-$fsuf
          return 1
        fi

        function _gitstatus_cleanup_$name-$fsuf() {
          emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent
          local pair=${${(%):-%N}#_gitstatus_cleanup_}
          local name=${pair%%-*}
          local fsuf=${pair#*-}
          (( _GITSTATUS_CLIENT_PID_$name == sysparams[pid] )) || return
          gitstatus_stop$fsuf $name
        }
        if ! add-zsh-hook zshexit _gitstatus_cleanup_$name-$fsuf; then
          unfunction _gitstatus_cleanup_$name-$fsuf
          return 1
        fi

        if (( lock_fd != -1 )); then
          zf_rm -- $file_prefix.lock || return
          zsystem flock -u $lock_fd  || return
        fi
        unset _GITSTATUS_LOCK_FD_$name

        typeset -gi _GITSTATUS_STATE_$name=2
      fi
    }
  } always {
    local -i err=$?
    (( stderr_fd )) && exec 2>&$stderr_fd {stderr_fd}>&-
    (( err == 0  )) && return

    gitstatus_stop$fsuf $name

    setopt prompt_percent no_prompt_subst no_prompt_bang
    (( $+functions[p10k] )) && p10k clear-instant-prompt
    print -ru2  -- ''
    print -Pru2 -- '[%F{red}ERROR%f]: gitstatus failed to initialize.'
    print -ru2  -- ''
    if [[ -n $culprit ]]; then
      print -ru2 -- $culprit
      return err
    fi
    if [[ -s $xtrace ]]; then
      print -ru2  -- ''
      print -Pru2 -- "  Zsh log (%U${xtrace//\%/%%}%u):"
      print -Pru2 -- '%F{yellow}'
      print -lru2 -- "${(@)${(@f)$(<$xtrace)}/#/    }"
      print -Pnru2 -- '%f'
    fi
    if [[ -s $daemon_log ]]; then
      print -ru2   -- ''
      print -Pru2  -- "  Daemon log (%U${daemon_log//\%/%%}%u):"
      print -Pru2  -- '%F{yellow}'
      print -lru2  -- "${(@)${(@f)$(<$daemon_log)}/#/    }"
      print -Pnru2 -- '%f'
    fi
    if [[ $GITSTATUS_LOG_LEVEL == DEBUG ]]; then
      print -ru2   -- ''
      print -ru2   -- '  System information:'
      print -Pru2  -- '%F{yellow}'
      print -ru2   -- "    zsh:      $ZSH_VERSION"
      print -ru2   -- "    uname -a: $(command uname -a)"
      print -Pru2  -- '%f'
      print -ru2   -- '  If you need help, open an issue and attach this whole error message to it:'
      print -ru2   -- ''
      print -Pru2  -- '    %Uhttps://github.com/romkatv/gitstatus/issues/new%u'
    else
      print -ru2   -- ''
      local home=~
      local zshrc=${${${(q)${ZDOTDIR:-~}}/#${(q)home}/'~'}//\%/%%}/.zshrc
      print -Pru2   -- "  Add the following parameter to %U$zshrc%u for extra diagnostics on error:"
      print -ru2   -- ''
      print -Pru2  -- '    %BGITSTATUS_LOG_LEVEL=DEBUG%b'
      print -ru2   -- ''
      print -ru2   -- '  Restart Zsh to retry gitstatus initialization:'
      print -ru2   -- ''
      print -Pru2   -- '    %F{green}%Uexec%u zsh%f'
    fi
  }
}

# Stops gitstatusd if it's running.
#
# Usage: gitstatus_stop NAME.
function gitstatus_stop"${1:-}"() {
  emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent

  local fsuf=${${(%):-%N}#gitstatus_stop}

  if (( ARGC != 1 )); then
    print -ru2 -- "gitstatus_stop: exactly one positional argument is required"
    return 1
  fi

  local name=$1
  if [[ $name != [[:IDENT:]]## ]]; then
    print -ru2 -- "gitstatus_stop: invalid positional argument: $name"
    return 1
  fi

  local state_var=_GITSTATUS_STATE_$name
  local req_fd_var=_GITSTATUS_REQ_FD_$name
  local resp_fd_var=_GITSTATUS_RESP_FD_$name
  local lock_fd_var=_GITSTATUS_LOCK_FD_$name
  local client_pid_var=_GITSTATUS_CLIENT_PID_$name
  local daemon_pid_var=GITSTATUS_DAEMON_PID_$name
  local inflight_var=_GITSTATUS_NUM_INFLIGHT_$name
  local file_prefix_var=_GITSTATUS_FILE_PREFIX_$name
  local dirty_max_index_size_var=_GITSTATUS_DIRTY_MAX_INDEX_SIZE_$name

  local req_fd=${(P)req_fd_var}
  local resp_fd=${(P)resp_fd_var}
  local lock_fd=${(P)lock_fd_var}
  local daemon_pid=${(P)daemon_pid_var}
  local file_prefix=${(P)file_prefix_var}

  local cleanup=_gitstatus_cleanup_$name-$fsuf
  local process=_gitstatus_process_response_$name-$fsuf

  if (( $+functions[$cleanup] )); then
    add-zsh-hook -d zshexit $cleanup
    unfunction -- $cleanup
  fi

  if (( $+functions[$process] )); then
    [[ -n $resp_fd ]] && zle -F $resp_fd
    unfunction -- $process
  fi

  [[ $daemon_pid  == <1-> ]] && kill -- -$daemon_pid 2>/dev/null
  [[ $file_prefix == /*   ]] && zf_rm -f -- $file_prefix.lock $file_prefix.fifo
  [[ $lock_fd     == <1-> ]] && zsystem flock -u $lock_fd
  [[ $req_fd      == <1-> ]] && exec {req_fd}>&-
  [[ $resp_fd     == <1-> ]] && exec {resp_fd}>&-

  unset $state_var $req_fd_var $lock_fd_var $resp_fd_var $client_pid_var $daemon_pid_var
  unset $inflight_var $file_prefix_var $dirty_max_index_size_var

  unset VCS_STATUS_RESULT
  _gitstatus_clear$fsuf
}

# Usage: gitstatus_check NAME.
#
# Returns 0 if and only if `gitstatus_start NAME` has succeeded previously.
# If it returns non-zero, gitstatus_query NAME is guaranteed to return non-zero.
function gitstatus_check"${1:-}"() {
  emulate -L zsh -o no_aliases -o extended_glob -o typeset_silent

  local fsuf=${${(%):-%N}#gitstatus_check}

  if (( ARGC != 1 )); then
    print -ru2 -- "gitstatus_check: exactly one positional argument is required"
    return 1
  fi

  local name=$1
  if [[ $name != [[:IDENT:]]## ]]; then
    print -ru2 -- "gitstatus_check: invalid positional argument: $name"
    return 1
  fi

  (( _GITSTATUS_STATE_$name == 2 ))
}

(( ${#_gitstatus_opts} )) && setopt ${_gitstatus_opts[@]}
'builtin' 'unset' '_gitstatus_opts'
