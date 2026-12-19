{
  authelia,
  runCommand,
  jq,
}:
translations:
let
  normalized = builtins.mapAttrs (
    _: values:
    (if values ? ru then { "ru-RU" = values.ru; } else { })
    // builtins.removeAttrs values [ "ru" ]
  ) translations;
in
runCommand "authelia-locales"
  {
    nativeBuildInputs = [ jq ];
    src = authelia.src;
    overrides = builtins.toJSON normalized;
    passAsFile = [ "overrides" ];
  }
  ''
    mkdir -p "$out/locales"
    jq '
      reduce (to_entries[]) as $translation ({};
        reduce ($translation.value | to_entries[]) as $locale (.;
          .[$locale.key][$translation.key] = $locale.value
        )
      )
    ' "$overridesPath" > locale-overrides.json
    jq -r 'keys[]' locale-overrides.json | while IFS= read -r locale; do
      mkdir -p "$out/locales/$locale"
      jq --arg locale "$locale" --slurpfile overrides locale-overrides.json \
        '. + $overrides[0][$locale]' \
        "$src/internal/server/locales/$locale/portal.json" \
        > "$out/locales/$locale/portal.json"
    done
    if [[ -d "$out/locales/ru-RU" ]]; then
      mkdir -p "$out/locales/ru"
      ln -s ../ru-RU/portal.json "$out/locales/ru/portal.json"
    fi
  ''
