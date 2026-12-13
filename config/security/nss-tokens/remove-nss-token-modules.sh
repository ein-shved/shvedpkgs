database=$1

if [[ ! -f "$database" ]] || ! grep -qxE 'name=(eToken|Rutoken PKCS11)' "$database"; then
    exit 0
fi

# Do not initialize NSS here: loading an old token module can itself spin or hang
# while pcscd is unavailable. Only remove the two module records we registered.
umask 077
filtered=$(mktemp "${database}.XXXXXX")
trap 'rm -f -- "$filtered"' EXIT
awk 'BEGIN { RS = ""; ORS = "\n\n" }
     !/(^|\n)name=(eToken|Rutoken PKCS11)(\n|$)/' "$database" > "$filtered"

backup="${database}.before-smartcard-cleanup"
if [[ ! -e "$backup" && ! -L "$backup" ]]; then
    cp -p -- "$database" "$backup"
fi

# Write through any symlink and preserve its target inode: Firefox/Thunderbird
# profiles can share this file with Chromium's NSS database.
cat "$filtered" > "$database"
