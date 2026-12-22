{ pkgs, config, ... }:
{
  config = {
    environment.graphicPackages = [
      pkgs.ungoogled-chromium
    ];
    programs.chromium = {
      enable = config.hardware.isGraphic;
      defaultSearchProviderEnabled = true;
      defaultSearchProviderSearchURL = "https://duckduckgo.com/?q={searchTerms}";
      defaultSearchProviderSuggestURL = "https://duckduckgo.com/ac/?q={searchTerms}&type=list";
      extraOpts = {
        "DefaultSearchProviderName" = "DuckDuckGo";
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
