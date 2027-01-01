#######################
# Aliases & Functions #
#######################

# Configuration
alias oc='emacsclient --create-frame --no-wait /config'
alias ocd='cd /config'

# Zsh
alias rz='source ~/.zshrc'

# Files
alias gmod='__smod 0755 0644'
alias gmodg='__smod 0775 0664'

# GPG
alias gpg-e='gpg --edit-key'
alias gpg-cs='gpg --check-sigs'

# Emacs
alias ec='emacsclient'
alias ecc='emacsclient --create-frame --no-wait'
alias ect='emacsclient --tty'

# Miscellaneous
alias ra='ranger'
alias sra='sudo ranger'
alias e='codium .'
alias wn='watch -n 1 nmcli'
alias di='diceware --fr -s 8'

# Easter Eggs
alias love='echo ❤️'

##
## Functions
##

# Files
__smod() {
    if [ $# -ne 3 ]; then
        echo "usage: __smod <dmod> <fmod> <dir>"
        return 1
    fi

    local dmod=$1
    local fmod=$2
    local dir=$3

    find $dir -type d -print0 | xargs -0 chmod $dmod
    find $dir -type f -print0 | xargs -0 chmod $fmod
}


# Random string generation
random-string() {
    if [[ $# -ne 1 ]]; then
        echo "usage: random-string <num_chars>"
        return 1
    fi

    tr -dc 'A-Za-z0-9!"#$%&'\''()*+,-./:;<=>?@[\]^_`{|}~' < /dev/random \
        | head -c $1; echo
}
