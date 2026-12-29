{
  config,
  lib,
  pkgs,
  ...
}:
let
  barHeight = 36;
  # Standalone Home Manager sessions can inherit only LANG from the distribution.
  timeLocale = config.i18n.extraLocaleSettings.LC_TIME or config.i18n.defaultLocale;
  calendar = ''LC_TIME="''${LC_TIME:-${timeLocale}}" ${lib.getExe pkgs.waybar-calendar}'';
  # The calendar only owns its D-Bus name while a window is open.
  closePopup = "${lib.getExe' pkgs.glib "gapplication"} action org.shvedpkgs.WaybarCalendar close-popup 2>/dev/null || true";
  afterPopup = command: "${closePopup}; exec ${command}";
  language = {
    format = "{}";
    format-en = "EN";
    format-ru = "RU";
  };
  workspaces = {
    format = "{icon}";
  };
in
{
  hm.programs.waybar = {
    enable = config.hardware.isGraphic;
    systemd.enable = true;
    systemd.targets = [ "niri.service" ];
    style = ./style.css;
    settings = {
      topBar = {
        position = "top"; # Waybar position (top|bottom|left|right)
        height = barHeight;
        exclusive = true;
        # "width": 1280 # Waybar width
        spacing = 8;
        fixed-center = false;
        # Choose the order of the modules
        modules-left = [
          "hyprland/workspaces"
          "niri/workspaces"
          # "custom/media"
        ];
        modules-center = [
          "hyprland/window"
          "niri/window"
        ];
        modules-right = [
          "group/system"
          "custom/clock"
          "group/indicators"
        ];
        "group/system" = {
          orientation = "horizontal";
          modules = [
            "group/audio"
            "power-profiles-daemon"
            "cpu"
            "memory"
            "battery"
          ];
        };
        "group/indicators" = {
          orientation = "horizontal";
          modules = [
            "tray"
            "hyprland/language"
            "niri/language"
            "custom/notification"
          ];
        };
        keyboard-state = {
          numlock = true;
          capslock = true;
          format = "{name} {icon}";
          format-icons = {
            locked = " ";
            unlocked = " ";
          };
        };
        tray = {
          icon-size = 28;
          spacing = 10;
        };
        "custom/clock" = {
          exec = "${calendar} clock";
          on-click = "${calendar} popup ${toString barHeight}";
          on-click-right = "${calendar} year";
          tooltip = false;
          escape = true;
          exec-on-event = false;
          restart-interval = 5;
        };
        cpu = {
          format = "{icon}";
          format-icons = [
            "󰾆"
            "󰾅"
            "󰓅"
          ];
          tooltip-format = "CPU {usage}%";
        };
        memory = {
          format = "{icon}";
          format-icons = [
            "󰪞"
            "󰪟"
            "󰪠"
            "󰪡"
            "󰪢"
            "󰪣"
            "󰪤"
            "󰪥"
          ];
          tooltip-format = "RAM {percentage}%";
        };
        battery = {
          cursor = false;
          on-click-release = closePopup;
          states = {
            # "good": 95
            warning = 30;
            critical = 15;
          };
          format = "{icon}";
          full-at-plugged = true;
          format-charging = "󱐋{icon}";
          format-plugged = " {icon}";
          format-alt = "{time} {icon}";
          tooltip-format = "{capacity}% · {timeTo}";
          # "format-good": "" # An empty format will hide the module
          # "format-full": ""
          format-icons = [
            " "
            " "
            " "
            " "
            " "
          ];
        };
        power-profiles-daemon = {
          on-click-release = closePopup;
          on-click-right-release = closePopup;
          format = "{icon}";
          tooltip-format = "Power profile: {profile}\nDriver: {driver}";
          tooltip = true;
          format-icons = {
            default = " ";
            performance = " ";
            balanced = " ";
            power-saver = " ";
          };
        };
        "group/audio" = {
          orientation = "horizontal";
          drawer = {
            click-to-reveal = true;
            # Expand to the left so the volume icon stays in place.
            transition-left-to-right = false;
          };
          modules = [
            "pulseaudio"
            "pulseaudio/slider"
          ];
        };
        pulseaudio = {
          # "scroll-step": 1 # % can be a float
          format = "{icon}";
          format-bluetooth = "{icon} ";
          format-bluetooth-muted = "{icon} ";
          tooltip-format = "{desc} · {volume}%";
          format-icons =
            lib.concatMapAttrs
              (port: prefix: {
                ${port} = map (icon: "${prefix}${icon}") [
                  ""
                  ""
                  ""
                ];
                "${port}-muted" = "${prefix}";
              })
              {
                default = "";
                headphone = " ";
                hands-free = "󱡏 ";
                headset = "󰋎 ";
                phone = " ";
                portable = " ";
                car = " ";
              };
          # Leave the press event to the group's click-to-reveal drawer.
          on-click-release = closePopup;
          on-click-middle = afterPopup "${lib.getExe' pkgs.pulseaudio "pactl"} set-sink-mute @DEFAULT_SINK@ toggle";
          on-click-right = afterPopup (lib.getExe pkgs.pavucontrol);
        };
        # TODO(Shvedov)
        # "custom/media" = {
        #   format = "{icon} {}";
        #   return-type = "json";
        #   max-length = 40;
        #   format-icons = {
        #     spotify = "";
        #     default = "🎜";
        #   };
        #   escape = true;
        #   exec = "$HOME/.config/waybar/mediaplayer.py 2> /dev/null"; # Script in resources folder;
        #   # "exec": "$HOME/.config/waybar/mediaplayer.py --player spotify 2> /dev/null" # Filter player based on name
        # };
        #"custom/power" = {
        #  format = "⏻ ";
        #  tooltip = false;
        #  menu = "on-click";
        #  menu-file = ./power_menu.xml; # Menu file in resources folder
        #  menu-actions = {
        #    shutdown = "shutdown";
        #    reboot = "reboot";
        #    suspend = "systemctl suspend";
        #    hibernate = "systemctl hibernate";
        #  };
        #};
        "hyprland/workspaces" = workspaces;
        "niri/workspaces" = workspaces // {
          all-outputs = false;
        };
        "niri/window".separate-outputs = true;

        "hyprland/language" = language;
        "niri/language" = language;

        "custom/notification" = {
          tooltip = false;
          format = "{icon}";
          format-icons = {
            notification = "";
            none = "";
            dnd-notification = "";
            dnd-none = "";
            inhibited-notification = "";
            inhibited-none = "";
            dnd-inhibited-notification = "";
            dnd-inhibited-none = "";
          };
          return-type = "json";
          exec-if = "which swaync-client";
          exec = "swaync-client -swb";
          on-click = afterPopup "swaync-client -t -sw";
          on-click-right = afterPopup "swaync-client -d -sw";
          escape = true;
        };
      };
    };
  };
}
