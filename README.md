# powerlevel10k-git-backend

A git backend for [Powerlevel10k](https://github.com/romkatv/powerlevel10k) that asks the `git`
command for status instead of `gitstatusd`.

`gitstatusd` reads repositories through its own fork of libgit2, so it reports "not a repo" in any
repository that uses a feature the fork doesn't know: reftable, SHA-256, `relativeWorktrees`,
`worktreeConfig` and whatever git adds next
([powerlevel10k#2728](https://github.com/romkatv/powerlevel10k/issues/2728)). This backend supports
whatever your `git` supports.

It continues the `GITSTATUS_BACKEND=git` work that romkatv
[started](https://github.com/romkatv/powerlevel10k/issues/2913#issuecomment-3939238041) in the
[git-backend branch of gitstatus](https://github.com/romkatv/gitstatus/tree/git-backend). The zsh
API and the wire protocol of gitstatus are unchanged; only the daemon is different. Powerlevel10k
itself isn't patched: it loads the backend from the directory that `POWERLEVEL9K_GITSTATUS_DIR`
names.

## Install

The plugin only sets `POWERLEVEL9K_GITSTATUS_DIR`, so it can be loaded anywhere in `~/.zshrc`,
before or after Powerlevel10k. Restart zsh afterwards.

Manually:

```zsh
git clone https://github.com/z0rc/powerlevel10k-git-backend ~/.local/share/powerlevel10k-git-backend
echo 'source ~/.local/share/powerlevel10k-git-backend/powerlevel10k-git-backend.plugin.zsh' >>~/.zshrc
```

| Plugin manager | Configuration |
|---|---|
| [zinit](https://github.com/zdharma-continuum/zinit) | `zinit light z0rc/powerlevel10k-git-backend` |
| [antidote](https://github.com/mattmc3/antidote) | `z0rc/powerlevel10k-git-backend` in `.zsh_plugins.txt` |
| [zimfw](https://github.com/zimfw/zimfw) | `zmodule z0rc/powerlevel10k-git-backend` in `.zimrc` |
| [sheldon](https://github.com/rossmacarthur/sheldon) | `sheldon add powerlevel10k-git-backend --github z0rc/powerlevel10k-git-backend` |
| Oh My Zsh | clone into `$ZSH_CUSTOM/plugins/powerlevel10k-git-backend`, add `powerlevel10k-git-backend` to `plugins` |

To go back to `gitstatusd`, remove the plugin and restart zsh.

## How it stays out of the way

Nothing runs in the shell that draws the prompt. gitstatus forks one background zsh per shell at
startup; that process runs `git`, parses the output with zsh builtins and sends the result back
through a pipe that zle watches. Powerlevel10k keeps showing the previous status of the repository
until the new one arrives, and waits for a new directory only as long as
`POWERLEVEL9K_VCS_MAX_SYNC_LATENCY_SECONDS` allows. Transient prompt and instant prompt work as
before.

Queries run with
[`GIT_OPTIONAL_LOCKS=0`](https://git-scm.com/docs/git#Documentation/git.txt-GITOPTIONALLOCKS), so
a status computed for the prompt never holds `index.lock` while you run a git command yourself.
With the lock allowed, 5 of 60 `git add` calls racing a background `git status` failed with
"Unable to create index.lock"; without it, none.

A query that isn't done in 10 seconds is abandoned and its git processes are killed, so that one
repository where git hangs doesn't take the git status away from every other directory.

## Git configuration

Your configuration can't break the parsing:

- Only plumbing and `git status --porcelain -z` are used. Everything that config could change in
  them is set on the command line: renames, ahead/behind, submodule handling, pager.
- The commit summary comes from `git cat-file`, because `git log` obeys `log.showSignature`,
  `format.pretty` and `i18n.logOutputEncoding`.
- The push remote is read from `branch.<name>.pushRemote` and `remote.pushDefault` and compared
  with the same branch there, as gitstatusd does, whatever `push.default` is.
- `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE` and the rest of `git rev-parse --local-env-vars` are
  removed from the daemon's environment, and a `git` alias or function in your shell isn't used.
- Git never prompts for credentials and never fetches from a promisor remote.

Settings that change what status means are respected, as in gitstatusd:
`status.showUntrackedFiles`, `bash.showDirtyState`, `bash.showUntrackedFiles`,
`url.<base>.insteadOf`, `safe.directory`, and whatever makes `git status` faster.

If `git status` itself fails, e.g. on an invalid value in your config or a required filter that
isn't installed, the prompt shows no git status instead of a clean repository.

`test/run.zsh` runs every check a second time with a config that changes the default output of
every command involved.

### Recommended

`git status` in AOSP `frameworks/base` (69,308 files), the way the backend runs it:

| Config | Time |
|---|---|
| none | 158 ms |
| `core.untrackedCache=true` | 60 ms |
| and `core.fsmonitor=true` | 32 ms |

```zsh
git config --global core.untrackedCache true   # everywhere
git config core.fsmonitor true                 # in large repositories
```

Both caches live in the index, which the prompt doesn't write, so they are as fresh as your last
`git status`, `git add` or `git commit`.

## Performance

Median of 20 queries, index refreshed, `core.untrackedCache=true`, on one laptop
(`test/bench.zsh`). `-p` is the query Powerlevel10k waits for when it sees a directory for the
first time.

| Repository | Files | Full | Full, gitstatusd | `-p` | `-p`, gitstatusd |
|---|---|---|---|---|---|
| zsh-bench test repo | 10,000 | 4.3 ms | 0.8 ms | 2.2 ms | 0.1 ms |
| AOSP `build/make` | 1,794 | 4.0 ms | 1.7 ms | 1.9 ms | 0.1 ms |
| AOSP `frameworks/base` | 69,308 | 63 ms | 29 ms | 2.0 ms | 0.1 ms |
| Linux, `extensions.worktreeConfig` | 97,203 | 38 ms | not a repo | 3.0 ms | not a repo |

A query starts all its git commands at once. For that it guesses where the repository is (the
nearest `.git` directory, or what git said the last time) and which commits the branch and its
upstream are at (refs that aren't packed are plain files), and throws the results away if git
says otherwise. The first `-p` query of a new shell takes 3.1 ms in the 10,000-file repo.

[zsh-bench](https://github.com/romkatv/zsh-bench) with its `powerlevel10k` config and
`POWERLEVEL9K_VCS_MAX_SYNC_LATENCY_SECONDS=0.01`, the default of Powerlevel10k:

| | This backend | gitstatusd |
|---|---|---|
| `has_git_prompt` | 1 | 1 |
| `first_prompt_lag_ms` | 2.5 | 2.5 |
| `first_command_lag_ms` | 24.6 | 23.9 |
| `command_lag_ms` | 1.2 | 2.4 |
| `input_lag_ms` | 0.2 | 0.2 |

With the 3 ms that zsh-bench's own config sets, `has_git_prompt` is 0: the branch appears right
after the first prompt instead of with it.

What to expect elsewhere:

- Right after a clone or a checkout, git has to hash every file whose timestamp is as new as the
  index ([racy git](https://git-scm.com/docs/racy-git)). gitstatusd skips that check; git has no
  option to. The prompt cannot fix it either because it doesn't write the index. In a fresh clone
  of the 10,000-file repo `git status` takes 26-34 ms until you run it once yourself, and 5-7 ms
  after.
- Ahead/behind counts are cached per pair of commits, because counting walks the history: 20 ms
  on a Linux branch 8,566 commits behind its upstream.
- With 100,000 deleted files a query takes 0.31 s, 0.19 s of it `git status` itself; gitstatusd
  takes 0.09 s.
- When HEAD is tagged, finding the tag to show means reading every tag: 14 ms with the 956 tags
  of Linux. The answer is kept until HEAD or the tags change.
- `POWERLEVEL9K_VCS_MAX_INDEX_SIZE_DIRTY` skips the scan of the work tree in repositories with
  more files than that.

## Differences from gitstatusd

- `VCS_STATUS_NUM_SKIP_WORKTREE` and `VCS_STATUS_NUM_ASSUME_UNCHANGED` are always 0. Counting them
  takes 85-98 ms in the two large repositories above, and the Powerlevel10k configs don't show
  them.
- `VCS_STATUS_PUSH_REMOTE_URL` is `remote.<name>.pushurl` when it is set.
- `status.showUntrackedFiles=all` counts files inside untracked directories.
- A repository whose path contains a newline is reported as not a repository.
- Inside `.git/worktrees/<name>`, and inside a bare-looking directory within a work tree,
  gitstatusd reports the enclosing repository; this backend reports none.
- In a sparse checkout the files outside it aren't reported as deleted, which is what git does.
- `GITSTATUS_NUM_THREADS`, `GITSTATUS_DAEMON`, `GITSTATUS_CACHE_DIR` and `GITSTATUS_AUTO_INSTALL`
  have no effect. Nothing is downloaded.

## Trust

gitstatusd never runs anything. `git status` runs what the config of the repository tells it to,
in every repository you `cd` into: the `core.fsmonitor` hook and the clean filters of the files it
has to re-hash. It doesn't run pagers, hooks from `core.hooksPath`, `diff.external`,
`core.sshCommand`, aliases, or anything in submodules.

`git clone` doesn't copy config, so this matters for a `.git` directory you didn't create
yourself, such as one unpacked from an archive: the same exposure as typing `git status` there,
except that it happens on `cd`. Two cases where the backend is stricter than git:

- A directory inside a work tree that looks like a bare repository with its own config is not
  used ([`safe.bareRepository=explicit`](https://git-scm.com/docs/git-config#Documentation/git-config.txt-safebareRepository)).
  Bare repositories aren't reported at all, as with gitstatusd.
- Control characters in branch names, commit messages, URLs and rebase state are replaced with
  `?` before they reach the prompt.

Git refuses repositories owned by another user unless
[`safe.directory`](https://git-scm.com/docs/git-config#Documentation/git-config.txt-safedirectory)
allows them, and then the prompt shows no git status.

## Requirements

- zsh 5.1 or newer, like Powerlevel10k. The tests pass on 5.1.1, 5.2, 5.3.1, 5.4.2, 5.5.1, 5.6.2,
  5.7.1, 5.8, 5.8.1, 5.9 and 5.9.3.
- git 2.34 or newer. The tests pass on 2.34.1, 2.39.5, 2.43.0, 2.47.3 and 2.98.0.
- Linux or macOS; CI runs the tests on both. BSD is untested.

## Tests

```zsh
test/run.zsh                                           # fixture repos, plain and hostile config
test/run.zsh ~/gitstatus/gitstatus.plugin.zsh          # also compare with gitstatusd
test/install.zsh                                       # every way to install from this README
test/bench.zsh -r ~/gitstatus/gitstatus.plugin.zsh DIR...   # query latency in each DIR
```

CI runs the first three: the fixtures with zsh 5.1.1 to 5.9, with git 2.34.1 to the latest, on
Linux and on macOS with both Homebrew's and Apple's git.

The fixtures cover reftable with SHA-256, relative worktrees, split index, `GIT_DIR`, detached
HEAD, merge, rebase, cherry-pick, revert, bisect, stashes, tags, remotes and push remotes, and
repositories built to attack the backend: separator bytes and code in directory names, a bare
repository with an fsmonitor hook inside a work tree, control characters, a corrupt index. Every
check is repeated against gitstatusd, and wherever it can read the repository the two must report
the same values.

The large repositories for `test/bench.zsh`:

```zsh
git clone https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git
mkdir aosp && cd aosp
repo init -u https://android.googlesource.com/platform/manifest -b android-latest-release --depth=1
repo sync -c --no-tags frameworks/base build/make
```

## License

GPL-3.0, like [gitstatus](https://github.com/romkatv/gitstatus), which `gitstatus/gitstatus.plugin.zsh`
is derived from.
