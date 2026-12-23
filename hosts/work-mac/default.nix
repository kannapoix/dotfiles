{
  config,
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = with pkgs; [
    home-manager
  ];

  environment.variables = {
    EDITOR = "vim";
    VISUAL = "vim";
  };

  nix.settings.experimental-features = "nix-command flakes";

  system.configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;

  system.stateVersion = 5;

  nixpkgs.hostPlatform = "aarch64-darwin";

  nix.linux-builder = {
    enable = true;
    ephemeral = true;
    maxJobs = 6;
    # NixOS VM tests declare requiredSystemFeatures = ["nixos-test" "kvm"]; the
    # builder must advertise nixos-test or nix refuses to schedule them.
    supportedFeatures = ["kvm" "benchmark" "big-parallel" "nixos-test"];
    config = {
      virtualisation = {
        darwin-builder = {
          diskSize = 40 * 1024;
          memorySize = 8 * 1024;
        };
        cores = 6;
      };
    };
    # systems = [
    #   "x86_64-linux"
    #   "aarch64-linux"
    # ];
    # config.boot.binfmt.emulatedSystems = ["x86_64-linux"];
  };
  nix.settings.trusted-users = ["@admin"];

  system.primaryUser = "uk";

  networking = {
    computerName = "Work MacBook Pro";
    hostName = "work-mac";
  };

  fonts.packages = with pkgs; [
    udev-gothic-nf
  ];

  homebrew = {
    enable = true;
    taps = [
      "homebrew/core"
      "homebrew/cask"
    ];
    casks = [
      "session-manager-plugin"
    ];
    onActivation.cleanup = "uninstall";
  };

  system.defaults = {
    dock = {
      autohide = true;
      expose-group-apps = true;
      persistent-apps = [
        "/System/Applications/Utilities/Activity Monitor.app"
      ];
      wvous-tl-corner = 14; # Quick Note
      wvous-tr-corner = 12; # Notification Center
      wvous-bl-corner = 13; # Lock Screen
    };
    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
      TrackpadThreeFingerDrag = false;
    };
    CustomUserPreferences = {
      NSGlobalDomain = {
        "com.apple.mouse.scaling" = 3;
        "com.apple.trackpad.scaling" = 0.875;
      };
    };
  };
}
