#!/usr/bin/env zsh
#
# Usage: test/install.zsh [METHOD]...
#
# Installs the plugin into a temporary home the way README.md says, for every METHOD (all of them
# by default), and checks that a new interactive shell gets the backend. Git gives the HEAD of this
# checkout in place of the repository on GitHub.

emulate zsh -o err_return -o no_unset -o pipe_fail

typeset -r repo=z0rc/powerlevel10k-git-backend
typeset -r src=${0:A:h:h}
typeset -a methods=(manual zinit antidote zimfw sheldon ohmyzsh)
(( $# )) && methods=("$@")

function install-manual() {
  git clone -q https://github.com/$repo ~/.local/share/powerlevel10k-git-backend
  print 'source ~/.local/share/powerlevel10k-git-backend/powerlevel10k-git-backend.plugin.zsh' >>~/.zshrc
}

function install-zinit() {
  git clone -q --depth=1 https://github.com/zdharma-continuum/zinit ~/.local/share/zinit/zinit.git
  print -l 'source ~/.local/share/zinit/zinit.git/zinit.zsh' "zinit light $repo" >>~/.zshrc
}

function install-antidote() {
  git clone -q --depth=1 https://github.com/mattmc3/antidote ~/.antidote
  print $repo >~/.zsh_plugins.txt
  print -l 'source ~/.antidote/antidote.zsh' 'antidote load' >>~/.zshrc
}

function install-zimfw() {
  curl -fsSL --create-dirs -o ~/.zim/zimfw.zsh \
    https://github.com/zimfw/zimfw/releases/latest/download/zimfw.zsh
  print "zmodule $repo" >~/.zimrc
  print -l 'ZIM_HOME=~/.zim' 'source ~/.zim/init.zsh' >>~/.zshrc
  ZIM_HOME=~/.zim zsh ~/.zim/zimfw.zsh install -q
}

function install-sheldon() {
  local os=unknown-linux-musl arch=$(uname -m)
  [[ $OSTYPE != darwin* ]] || os=apple-darwin
  [[ $arch != arm64 ]] || arch=aarch64
  # The redirect gives the version. The API needs a token on the shared addresses of CI.
  local url=https://github.com/rossmacarthur/sheldon/releases
  local ver=${"$(curl -fsSLI -o /dev/null -w '%{url_effective}' $url/latest)":t}
  mkdir -p ~/bin
  curl -fsSL $url/download/$ver/sheldon-$ver-$arch-$os.tar.gz | tar -xz -C ~/bin sheldon
  path=(~/bin $path)
  sheldon init --shell zsh <<<y >/dev/null
  sheldon add powerlevel10k-git-backend --github $repo
  print -l 'path=(~/bin $path)' 'eval "$(sheldon source)"' >>~/.zshrc
}

function install-ohmyzsh() {
  git clone -q --depth=1 https://github.com/ohmyzsh/ohmyzsh ~/.oh-my-zsh
  git clone -q https://github.com/$repo ~/.oh-my-zsh/custom/plugins/powerlevel10k-git-backend
  print -l 'ZSH=~/.oh-my-zsh' 'plugins=(powerlevel10k-git-backend)' 'source $ZSH/oh-my-zsh.sh' \
    >>~/.zshrc
}

typeset -i failures
for method in $methods; do
  (
    export HOME=$(mktemp -d)
    {
      cd ~
      git config --global url.$src.insteadOf https://github.com/$repo
      git config --global --add url.$src.insteadOf https://github.com/$repo.git
      git config --global safe.directory '*'
      install-$method || exit
      # Managers print their own messages: progress of the download in the first shell, warnings
      # about the system in every one.
      zsh -ic exit &>/dev/null </dev/null
      out=(${(f)"$(zsh -ic 'print -r -- DIR=${POWERLEVEL9K_GITSTATUS_DIR-}' 2>/dev/null </dev/null)"})
      dir=${${(M)out:#DIR=*}#DIR=}
      # The file must be this backend and not gitstatus proper.
      [[ -r $dir/gitstatus.plugin.zsh &&
         "$(<$dir/gitstatus.plugin.zsh)" == *_gitstatus_backend_git* ]] || exit
    } always {
      cd /
      rm -rf -- $HOME
    }
  ) && print -r -- "ok   $method" || { print -r -- "FAIL $method"; (( ++failures )) }
done
exit $(( failures > 0 ))
