{ pkgs, config, ... }:
{
  config = {
    environment.graphicPackages = [
      (pkgs.ungoogled-chromium.override (old: {
        commandLineArgs =
          (old.commandLineArgs or "")
          + " --webrtc-ip-handling-policy=default"
          + " --enable-features=WebContentsForceDark";
      }))
    ];
    programs.chromium = {
      enable = config.hardware.isGraphic;
      defaultSearchProviderEnabled = true;
      defaultSearchProviderSearchURL = "https://duckduckgo.com/?q={searchTerms}";
      defaultSearchProviderSuggestURL = "https://duckduckgo.com/ac/?q={searchTerms}&type=list";
      extraOpts = {
        "DefaultSearchProviderName" = "DuckDuckGo";
        "RestoreOnStartup" = 1;
        "PasswordManagerEnabled" = false;
        "SpellcheckEnabled" = true;
        "SpellcheckLanguage" = [
          "ru-RU"
          "en-US"
        ];
      };
    };
  };
}
