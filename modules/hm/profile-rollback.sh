# shellcheck shell=bash
# Sourced by the activation script so the EXIT trap covers subsequent blocks.
# These variables are provided by HM initialization and profile-rollback.nix.
: "${hmProfileRollbackNixEnv:?}" "${hmProfileRollbackNixStore:?}"
: "${genProfilePath:?}" "${currentGenGcPath:?}" "${newGenPath:?}" "${hmProfileRollbackPackageProfile:?}"

hmProfileRollbackResolveProfile() {
    local profile=$1 target count=0
    while [[ -L $profile && $count -lt 40 ]]; do
        target=$(readlink -- "$profile") || break
        # Stop at the mutable profile, before its numbered generation link.
        if [[ $target =~ -[0-9]+-link$ || $target == /nix/store/* ]]; then
            break
        fi
        if [[ $target != /* ]]; then
            target="$(dirname -- "$profile")/$target"
        fi
        profile=$(realpath -ms -- "$target")
        count=$((count + 1))
    done
    printf '%s\n' "$profile"
}

hmProfileRollbackFindGeneration() {
    local profile=$1 root=$2 target candidate number best=""
    target=$(readlink -- "$profile" 2>/dev/null) || target=""
    if [[ $target =~ -([0-9]+)-link$ && $(readlink -e -- "$profile") == "$root" ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
        return
    fi
    # The driver has already advanced the HM profile. Find the generation
    # retained by current-home, which only advances after successful activation.
    for candidate in "$profile"-*-link; do
        [[ -L $candidate ]] || continue
        [[ $(readlink -e -- "$candidate") == "$root" ]] || continue
        number=${candidate#"$profile"-}
        number=${number%-link}
        [[ $number =~ ^[0-9]+$ ]] || continue
        if [[ -z $best ]] || (( number > best )); then
            best=$number
        fi
    done
    printf '%s\n' "$best"
}

hmProfileRollbackRestore() {
    local profile=$1 generation=$2 root=$3
    if [[ -n $generation ]]; then
        "$hmProfileRollbackNixEnv" --profile "$profile" --switch-generation "$generation"
    else
        # The successful generation may have lost its numbered history link,
        # while current-home still protects its store path from collection.
        "$hmProfileRollbackNixEnv" --profile "$profile" --set "$root"
    fi
}

hmProfileRollbackStatus() {
    return "$1"
}

hmProfileRollbackOnExit() {
    local status=$?
    trap - EXIT
    set +e
    if (( status != 0 )); then
        warnEcho "Activation failed; restoring previous Nix profiles." >&2
        if [[ -n $hmProfileRollbackPackageRoot ]]; then
            if ! hmProfileRollbackRestore "$hmProfileRollbackPackageProfile" \
                "$hmProfileRollbackPackageGeneration" "$hmProfileRollbackPackageRoot"; then
                warnEcho "Could not restore the package profile: $hmProfileRollbackPackageProfile" >&2
            fi
        fi
        if [[ -n $hmProfileRollbackHomeRoot ]]; then
            if ! hmProfileRollbackRestore "$genProfilePath" \
                "$hmProfileRollbackHomeGeneration" "$hmProfileRollbackHomeRoot"; then
                warnEcho "Could not restore the Home Manager profile: $genProfilePath" >&2
            fi
            # A failure during HM's final bookkeeping may already have moved
            # current-home. Keep the next recovery anchored to the old success.
            if [[ $(readlink -e -- "$currentGenGcPath") != "$hmProfileRollbackHomeRoot" ]]; then
                if ! "$hmProfileRollbackNixStore" --realise "$hmProfileRollbackHomeRoot" \
                    --add-root "$currentGenGcPath" >/dev/null; then
                    warnEcho "Could not restore the successful-generation GC root." >&2
                fi
            fi
        elif [[ -L $currentGenGcPath && $(readlink -e -- "$currentGenGcPath") == "$newGenPath" ]]; then
            # A failed first deployment must not become the next attempt's
            # supposedly successful predecessor.
            if ! rm -f -- "$currentGenGcPath"; then
                warnEcho "Could not remove the failed first-generation GC root." >&2
            fi
        fi
    fi

    # Run HM's original EXIT handler (temporary GC-root cleanup), with the
    # activation's status available to it, and retain the original exit status.
    if [[ -n $hmProfileRollbackPreviousExit ]]; then
        hmProfileRollbackStatus "$status"
        eval "$hmProfileRollbackPreviousExit"
    fi
    exit "$status"
}

if [[ ! -v DRY_RUN ]]; then
    hmProfileRollbackPackageProfile=$(hmProfileRollbackResolveProfile "$hmProfileRollbackPackageProfile")
    hmProfileRollbackPackageRoot=$(readlink -e -- "$hmProfileRollbackPackageProfile") || hmProfileRollbackPackageRoot=""
    hmProfileRollbackPackageGeneration=""
    if [[ -n $hmProfileRollbackPackageRoot ]]; then
        hmProfileRollbackPackageGeneration=$(hmProfileRollbackFindGeneration \
            "$hmProfileRollbackPackageProfile" "$hmProfileRollbackPackageRoot")
    fi
    hmProfileRollbackHomeRoot=${oldGenPath-}
    hmProfileRollbackHomeGeneration=""
    if [[ -n $hmProfileRollbackHomeRoot ]]; then
        hmProfileRollbackHomeGeneration=$(hmProfileRollbackFindGeneration \
            "$genProfilePath" "$hmProfileRollbackHomeRoot")
    fi

    hmProfileRollbackPreviousExit=$(trap -p EXIT)
    if [[ -n $hmProfileRollbackPreviousExit ]]; then
        # trap -p emits a shell-quoted argument. Decode that argument without
        # executing its contents until the activation actually exits.
        hmProfileRollbackPreviousExit=${hmProfileRollbackPreviousExit#trap -- }
        hmProfileRollbackPreviousExit=${hmProfileRollbackPreviousExit% EXIT}
        eval "hmProfileRollbackPreviousExit=$hmProfileRollbackPreviousExit"
    fi
    trap hmProfileRollbackOnExit EXIT
fi
