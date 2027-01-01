# powerlevel10k-git-backend

A git backend for [Powerlevel10k](https://github.com/romkatv/powerlevel10k) that gets the status of
a repository from the `git` command and not from `gitstatusd`.

`gitstatusd` reads repositories with its own fork of libgit2. If a repository uses a feature that
the fork does not know, `gitstatusd` reports that the directory is not a repository
([powerlevel10k#2728](https://github.com/romkatv/powerlevel10k/issues/2728)). Examples are
reftable, SHA-256, `relativeWorktrees` and `worktreeConfig`. This backend can read each repository
that your `git` can read.

The backend continues the `GITSTATUS_BACKEND=git` work that romkatv
[started](https://github.com/romkatv/powerlevel10k/issues/2913#issuecomment-3939238041) in the
[git-backend branch of gitstatus](https://github.com/romkatv/gitstatus/tree/git-backend). The zsh
API and the wire protocol of gitstatus do not change. Only the daemon is different. The plugin does
not patch Powerlevel10k. Powerlevel10k loads the backend from the directory that
`POWERLEVEL9K_GITSTATUS_DIR` gives.

## Install

The plugin sets `POWERLEVEL9K_GITSTATUS_DIR` and does nothing else. Thus you can load it before or
after Powerlevel10k in `~/.zshrc`.

To install the plugin manually, clone the repository. Then source the plugin file from `~/.zshrc`:

```zsh
git clone https://github.com/z0rc/powerlevel10k-git-backend ~/.local/share/powerlevel10k-git-backend
echo 'source ~/.local/share/powerlevel10k-git-backend/powerlevel10k-git-backend.plugin.zsh' >>~/.zshrc
```

If you use a plugin manager, use the applicable configuration:

| Plugin manager | Configuration |
|---|---|
| [zinit](https://github.com/zdharma-continuum/zinit) | `zinit light z0rc/powerlevel10k-git-backend` |
| [antidote](https://github.com/mattmc3/antidote) | `z0rc/powerlevel10k-git-backend` in `.zsh_plugins.txt` |
| [zimfw](https://github.com/zimfw/zimfw) | `zmodule z0rc/powerlevel10k-git-backend` in `.zimrc` |
| [sheldon](https://github.com/rossmacarthur/sheldon) | `sheldon add powerlevel10k-git-backend --github z0rc/powerlevel10k-git-backend` |
| Oh My Zsh | clone into `$ZSH_CUSTOM/plugins/powerlevel10k-git-backend`, add `powerlevel10k-git-backend` to `plugins` |

Start zsh again after you install the plugin. To use `gitstatusd` again, remove the plugin and
start zsh again.

## How it works

The shell that shows the prompt does not run git. At startup, gitstatus starts one background zsh
process for each shell. That process runs `git`, reads the output with zsh builtins, and sends the
result through a pipe that zle monitors. Powerlevel10k shows the previous status of the repository
until the new status arrives. For a directory that it sees for the first time, Powerlevel10k waits
no longer than `POWERLEVEL9K_VCS_MAX_SYNC_LATENCY_SECONDS`. Transient prompt and instant prompt
operate as they do with `gitstatusd`.

A query starts all its git commands at the same time. To do this, the backend makes an estimate of
the repository location and of the commits of the branch and its upstream. If git gives a different
answer, the backend does not use the results that came from the estimate.

Queries run with
[`GIT_OPTIONAL_LOCKS=0`](https://git-scm.com/docs/git#Documentation/git.txt-GITOPTIONALLOCKS).
Without this setting, a query can hold `index.lock` and cause your own git command to fail.

The backend stops a query that is not complete after 10 seconds and kills the git processes of that
query. Thus a repository where git does not respond cannot block the status of other directories.

## Git configuration

Your git configuration cannot change the output that the backend reads:

- The backend uses only plumbing commands and `git status --porcelain -z`. The command line sets
  each option that configuration can change in them: renames, ahead and behind counts, submodules
  and the pager.
- The commit summary comes from `git cat-file`, because `git log` obeys `log.showSignature`,
  `format.pretty` and `i18n.logOutputEncoding`.
- The backend reads the push remote from `branch.<name>.pushRemote` and `remote.pushDefault`. It
  compares the branch with the branch of the same name on that remote, for all values of
  `push.default`. `gitstatusd` does the same.
- The backend removes `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE` and the other variables of
  `git rev-parse --local-env-vars` from the environment of the daemon. It does not use a `git`
  alias or function from your shell.
- Git does not ask for credentials. With git 2.45 or newer, git also does not fetch from a
  promisor remote.

The backend obeys the settings that change the meaning of the status, as `gitstatusd` does:
`status.showUntrackedFiles`, `bash.showDirtyState`, `bash.showUntrackedFiles`,
`url.<base>.insteadOf` and `safe.directory`. It also obeys the settings that decrease the time of
`git status`.

If `git status` fails, the prompt shows no git status. It does not show a clean repository.
Examples of causes are an invalid value in your configuration and a required filter that is not
installed.

`test/run.zsh` does each check a second time with a configuration that changes the default output
of each command that the backend uses.

### Recommended settings

The table shows the time of `git status` in AOSP `frameworks/base`, which has 69,308 files. The
command has the options that the backend uses.

| Config | Time |
|---|---|
| none | 158 ms |
| `core.untrackedCache=true` | 60 ms |
| and `core.fsmonitor=true` | 32 ms |

```zsh
git config --global core.untrackedCache true   # everywhere
git config core.fsmonitor true                 # in large repositories
```

Git keeps the two caches in the index. The prompt does not write the index. Thus the caches are as
new as your last `git status`, `git add` or `git commit`.

## Performance

The table shows the median of 20 queries from `test/bench.zsh` on one laptop. The index was up to
date and `core.untrackedCache` was `true`. `-p` is the query that Powerlevel10k waits for when it
sees a directory for the first time.

| Repository | Files | Full | Full, gitstatusd | `-p` | `-p`, gitstatusd |
|---|---|---|---|---|---|
| zsh-bench test repo | 10,000 | 4.3 ms | 0.8 ms | 2.2 ms | 0.1 ms |
| AOSP `build/make` | 1,794 | 4.0 ms | 1.7 ms | 1.9 ms | 0.1 ms |
| AOSP `frameworks/base` | 69,308 | 63 ms | 29 ms | 2.0 ms | 0.1 ms |
| Linux, `extensions.worktreeConfig` | 97,203 | 38 ms | not a repo | 3.0 ms | not a repo |

[zsh-bench](https://github.com/romkatv/zsh-bench) gives the results below with its `powerlevel10k`
configuration and `POWERLEVEL9K_VCS_MAX_SYNC_LATENCY_SECONDS=0.01`. This value is the default of
Powerlevel10k.

| | This backend | gitstatusd |
|---|---|---|
| `has_git_prompt` | 1 | 1 |
| `first_prompt_lag_ms` | 2.5 | 2.5 |
| `first_command_lag_ms` | 24.6 | 23.9 |
| `command_lag_ms` | 1.2 | 2.4 |
| `input_lag_ms` | 0.2 | 0.2 |

The configuration of zsh-bench sets this value to 3 ms. With 3 ms, `has_git_prompt` is 0: the
branch shows immediately after the first prompt and not with it.

These conditions change the time of a query:

- After a clone or a checkout, git must hash each file that has a timestamp as new as the index
  ([racy git](https://git-scm.com/docs/racy-git)). `gitstatusd` does not do this check, and git has
  no option to skip it. The prompt cannot correct this condition, because it does not write the
  index. Queries are slow until you run `git status` one time.
- To count the commits ahead and behind, git goes through the history. The backend keeps the
  result for each pair of commits.
- With 100,000 deleted files, a query takes 0.31 s. `gitstatusd` takes 0.09 s.
- When HEAD has a tag, git must read all tags to find the tag that the prompt shows. The backend
  keeps the answer until HEAD or the tags change. This needs zsh 5.6 or newer.
- In a repository with more files than `POWERLEVEL9K_VCS_MAX_INDEX_SIZE_DIRTY`, the backend does
  not scan the work tree.

## Differences from gitstatusd

- `VCS_STATUS_NUM_SKIP_WORKTREE` and `VCS_STATUS_NUM_ASSUME_UNCHANGED` are always 0. To count
  them, git must read the full index for each query, and the Powerlevel10k configurations do not
  show them.
- `VCS_STATUS_PUSH_REMOTE_URL` is `remote.<name>.pushurl` when that setting has a value.
- With `status.showUntrackedFiles=all`, the count of untracked files includes the files in
  untracked directories.
- The backend reports no repository for a path that contains a newline.
- In a directory in a work tree that looks like a bare repository, `gitstatusd` reports the
  repository around it. This backend reports no repository.
- In a sparse checkout, the backend does not report the files outside the checkout as deleted. Git
  does the same.
- `GITSTATUS_NUM_THREADS`, `GITSTATUS_DAEMON`, `GITSTATUS_CACHE_DIR` and `GITSTATUS_AUTO_INSTALL`
  have no effect. The backend downloads nothing.

## Trust

`gitstatusd` does not run programs. `git status` runs the programs that the configuration of the
repository specifies, in each repository that you `cd` into. These programs are the
`core.fsmonitor` hook and the clean filters of the files that git must hash again. `git status`
does not run pagers, hooks from `core.hooksPath`, `diff.external`, `core.sshCommand`, aliases, or
programs in submodules.

Git older than 2.45 has one more case. In a partial clone, it can fetch missing objects from the
promisor remote, and the fetch runs the programs that the configuration specifies for the remote,
such as `core.sshCommand`.

`git clone` does not copy configuration. Thus the risk applies to a `.git` directory that you did
not make, for example one from an archive. The risk is the same as when you type `git status`
there, but it occurs when you `cd`.

In two cases the backend is stricter than git:

- The backend does not use a directory in a work tree that looks like a bare repository with its
  own configuration
  ([`safe.bareRepository=explicit`](https://git-scm.com/docs/git-config#Documentation/git-config.txt-safebareRepository)).
  It does not report bare repositories, and `gitstatusd` does not report them either.
- The backend replaces control characters in branch names, commit messages, URLs and rebase state
  with `?` before they go to the prompt.

Git refuses a repository that a different user owns unless
[`safe.directory`](https://git-scm.com/docs/git-config#Documentation/git-config.txt-safedirectory)
permits it. When git refuses a repository, the prompt shows no git status.

## Requirements

- zsh 5.5 or newer.
- git 2.34 or newer.
- Linux or macOS. CI runs the tests on the two. There are no tests on BSD.

## Tests

```zsh
test/run.zsh                                           # fixture repos, plain and hostile config
test/run.zsh ~/gitstatus/gitstatus.plugin.zsh          # also compare with gitstatusd
test/install.zsh                                       # every way to install from this README
test/bench.zsh -r ~/gitstatus/gitstatus.plugin.zsh DIR...   # query latency in each DIR
```

CI runs the first three commands. It runs the fixtures with zsh 5.5.1 to 5.9.3 and with git 2.34.1
to the latest version. It runs them on Linux, and on macOS with the git of Homebrew and the git of
Apple.

The fixtures include these repository features and states: reftable with SHA-256, relative
worktrees, split index, `GIT_DIR`, detached HEAD, merge, rebase, cherry-pick, revert, bisect,
stashes, tags, remotes and push remotes.

The fixtures also include repositories that try to attack the backend:

- separator bytes and code in directory names
- a bare repository with an fsmonitor hook in a work tree
- control characters
- a corrupt index

With the path to the gitstatus plugin as an argument, `test/run.zsh` also compares each result with
the result of `gitstatusd`. Where `gitstatusd` can read the repository, the two results must be the
same, apart from the differences above.

The commands below get the large repositories for `test/bench.zsh`:

```zsh
git clone https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git
mkdir aosp && cd aosp
repo init -u https://android.googlesource.com/platform/manifest -b android-latest-release --depth=1
repo sync -c --no-tags frameworks/base build/make
```

## License

GPL-3.0, the same as [gitstatus](https://github.com/romkatv/gitstatus).
`gitstatus/gitstatus.plugin.zsh` is derived from gitstatus.
