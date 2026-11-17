{
  imports = [
    ./.
    ./allowance.nix
    ./applications
    ./applications/editors/nixvim
    ./applications/emulators/wine
    ./applications/media/yandex-music.nix
    ./applications/misc/prusa-slicer
    ./applications/misc/translate-shell
    ./applications/networking/browsers/google-chrome
    ./applications/networking/p2p/transmission
    ./applications/version-management/git
    ./applications/virtualization/docker
    ./bashrc/bashrc.nix
    ./bashrc/inputrc.nix
    ./bashrc/starship.nix
    ./desktop
    ./desktop/anyrun
    ./desktop/awww
    ./desktop/dm
    ./desktop/dm/select.nix
    ./desktop/kitty
    ./desktop/niri
    ./desktop/niri/niri.nix
    ./desktop/nm-applet
    ./desktop/swaylock/default.nix
    ./desktop/waybar
    ./desktop/xdg
    ./desktop/xdg/mime
    ./exceptions
    ./hardware/bootable
    ./media
    ./media/mpv
    ./media/pipewire
    ./media/pulseaudio
    ./nix
    ./security/nss-tokens
    ./services
    ./services/codex
    ./services/home-assistant
    ./services/matrix/continuwuity
    ./services/matrix/livekit
    ./services/nas/api-key-generator
    ./services/nas/authelia
    ./services/nas/authelia/oidc.nix
    ./services/nas/authelia/users.nix
    ./services/nas/ftp
    ./services/nas/nginx
    ./services/nas/upnp
    ./services/navidrome
    ./services/suboxide
    ./services/networking/firewall.nix
    ./services/networking/ssh.nix
    ./services/printing
    ./tools/ccache
    ./tools/security/pass
    ./tools/system/top
    ./tools/text/ripgrep

    # Blocked
    # ./services/matrix/continuwuity
    # Disable self-written neovim configuration as it not used
    # ./applications/editors/neovim
    # Disable vim as it not used
    # ./applications/editors/vim
  ];
}
