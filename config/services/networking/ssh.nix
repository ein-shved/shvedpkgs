{
  services = {
    openssh = {
      enable = true;
      settings.X11Forwarding = true;
    };
  };
  programs.ssh.startAgent = true;
  hm.programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    settings."*" = {
      AddKeysToAgent = "no";
      Compression = false;
      ControlMaster = "no";
      ControlPath = "~/.ssh/master-%r@%n:%p";
      ControlPersist = "no";
      ForwardAgent = false;
      HashKnownHosts = false;
      ServerAliveCountMax = 3;
      ServerAliveInterval = 10;
      UserKnownHostsFile = "~/.ssh/known_hosts";
    };
  };
}
