# Completion is evaluated through this package's wrapper and upstream provider.
_nixos() {
    local -x PATH="@completion-path@:$PATH"
    local -a response own
    mapfile -d '' -t response < <(
        NIXOS_CLI_COMPLETE=bash @nixos@ "$COMP_CWORD" "${COMP_WORDS[@]}"
    )
    COMPREPLY=()
    (( ${#response[@]} >= 2 )) || return 0
    local count=${response[1]}
    own=("${response[@]:count+2}")
    local -a COMP_WORDS=("${response[@]:2:count}")
    local COMP_CWORD=${response[0]}
    if (( count )); then
        case ${COMP_WORDS[0]} in
            home-manager)
                local provider=@home-manager@/share/bash-completion/completions
                mapfile -d '' -t COMPREPLY < <(
                    "$BASH" --noprofile --norc -c '
                        source "$1"
                        shift
                        COMP_CWORD=$1
                        shift
                        COMP_WORDS=("$@")
                        _home-manager_completions
                        if (( ${#COMPREPLY[@]} )); then
                            printf "%s\0" "${COMPREPLY[@]}"
                        fi
                    ' nixos "$provider/home-manager" \
                        "$COMP_CWORD" "${COMP_WORDS[@]}"
                )
                ;;
            nixos-rebuild)
                local provider=@upstream@/share/bash-completion/completions
                source "$provider/nixos-rebuild.bash"
                _shtab_nixos_rebuild
                ;;
        esac
    fi
    COMPREPLY+=("${own[@]}")
    return 0
}
complete -o filenames -F _nixos nixos
