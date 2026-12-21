{
  config,
  pkgs,
  inputs,
  lib,
  ...
}:
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware-configuration.nix
    # development tools like node, compilers, etc.
    ./development.nix
    # workarounds for the ath11k Wi-Fi card
    ./ath11k.nix
  ];

  nixpkgs.overlays = [
    inputs.claude-desktop.overlays.default
  ];

  # MARK: Bootloader
  # Bootloader for this machine, which uses grub with an OS prober because it is
  # a triple-boot Windows 11 Pro / Linux Mint / NixOS setup.
  boot.loader.grub = {
    enable = true;
    useOSProber = false;
    device = "nodev";
    efiSupport = true;
    configurationLimit = 10;
    extraEntries = ''
      menuentry "Windows" --class windows {
        insmod part_gpt
        insmod fat
        insmod chain
        search --no-floppy --fs-uuid --set=root B822-534B
        chainloader /EFI/Microsoft/Boot/bootmgfw.efi
      }
      menuentry "Linux Mint" --class linuxmint {
        insmod part_gpt
        insmod ext2
        search --no-floppy --fs-uuid --set=root 4aa3fc7a-3794-4ff6-9c5e-79d93048d5c0
        configfile /boot/grub/grub.cfg
      }
      menuentry "UEFI Firmware Settings" --class efi {
        fwsetup
      }
      menuentry "Restart" {
        reboot
      }
      menuentry "Shut down" {
        halt
      }
    '';
    # Nice splash screen with Roboto font
    gfxmodeEfi = "1920x1200,auto";
    theme = ../../assets/grub-theme;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # MARK: Networking

  # IP, because it's sad to be alone.
  networking.hostName = "shinjitsu";
  networking.networkmanager.enable = true;
  networking.firewall.enable = true; # should be on by default anyway

  # Suspend/resume and init-retry workarounds for the flaky ath11k_pci Wi-Fi
  # driver live in ./ath11k.nix.

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # cert for Synology NAS
  security.pki.certificates = [
    (builtins.readFile ../../data/synology.pem)
  ];

  # Printing

  services.printing = {
    enable = true;
    drivers = with pkgs; [
      cups-filters
      cups-browsed
    ];
  };
  services.ipp-usb.enable = true;

  # Bluetooth
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true; # Show battery charge of Bluetooth devices
      };
    };
  };

  # Tailscale
  services.tailscale = {
    enable = true;
  };
  services.resolved.enable = true; # Tailscale breaks default DNS resolution
  networking.firewall.checkReversePath = "loose";

  # MARK: Formatting, timezone, internationalisation
  time.timeZone = lib.mkDefault null;
  services.automatic-timezoned.enable = true;
  # I'm in Japan and I want my locale to be US English but with
  # Japanese conventions for things like dates and numbers.
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "ja_JP.UTF-8";
    LC_IDENTIFICATION = "ja_JP.UTF-8";
    LC_MEASUREMENT = "ja_JP.UTF-8";
    LC_MONETARY = "ja_JP.UTF-8";
    LC_NAME = "ja_JP.UTF-8";
    LC_NUMERIC = "ja_JP.UTF-8";
    LC_PAPER = "ja_JP.UTF-8";
    LC_TELEPHONE = "ja_JP.UTF-8";
    LC_TIME = "ja_JP.UTF-8";
  };

  # Input method framework
  i18n.inputMethod = {
    type = "fcitx5";
    enable = true;
    fcitx5.addons = with pkgs; [
      fcitx5-mozc
      fcitx5-gtk
    ];
  };

  # MARK: Desktop environment

  # Enable the X11 windowing system in addition to Wayland (default in Plasma 6).
  # Some programs still need X11.
  services.xserver.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # Enable KDE Plasma.
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  programs.kdeconnect.enable = true;
  programs.kdeconnect.openFirewall = false; # primary use is over Tailscale

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;
  };

  # Disable hibernation (and corresponding UI elements in Plasma) since I don't
  # use it and haven't set it up properly.
  systemd.sleep.settings.Sleep.AllowHibernation = "no";

  # MARK: Users and permissions
  users.users.zabackary = {
    isNormalUser = true;
    description = "Zachary Cheng";
    extraGroups = [
      "networkmanager"
      "wheel"
      "dialout"
    ];
    packages = with pkgs; [
      kdePackages.kate
      #  thunderbird
    ];
  };

  # Install firefox.
  programs.firefox.enable = true;

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # FIXME: remove once Zotero updates their FF. Zotero doesn't fetch from the
  # web, so I don't think it's that insecure.
  nixpkgs.config.permittedInsecurePackages = [
    "firefox-esr-140-bin-unwrapped-140.17.0esr"
  ];

  # Enable the Flakes feature and the accompanying new nix command-line tool
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Add some caches
  nix.settings.substituters = [
    "https://cache.nixos.org/"
    "https://nix-community.cachix.org/"
  ];
  nix.settings.trusted-public-keys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "zed.cachix.org-1:/pHQ6dpMsAZk2DiP4WCL0p9YDNKWj2Q5FL20bNmw1cU="
  ];

  # MARK: System packages
  environment.systemPackages = with pkgs; [
    git
    vim
    wget
    bash
    imagemagickBig
    inputs.freeshow.packages.${stdenv.hostPlatform.system}.freeshow
    linux-wifi-hotspot
    ddcutil

    # GUI
    keepassxc

    # Plasma stuff
    kdePackages.kdepim-addons
    kde-rounded-corners
    inputs.kwin-effects-better-blur-dx.packages.${stdenv.hostPlatform.system}.default

    # AI slop
    claude-desktop
  ];

  # Fonts
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    fira-code
    fira-code-symbols
    nerd-fonts.fira-code
    montserrat
    roboto
    roboto-mono
    roboto-flex
    roboto-serif
    roboto-slab
    nerd-fonts.roboto-mono
  ];
  fonts.enableDefaultPackages = true;

  # Flatpaks
  services.flatpak.enable = true;

  # Appimage
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # https://nixos.wiki/wiki/OBS_Studio
  boot.extraModulePackages = with config.boot.kernelPackages; [
    v4l2loopback
  ];
  boot.extraModprobeConfig = ''
    options v4l2loopback devices=1 video_nr=1 card_label="OBS Virtual Camera" exclusive_caps=1
  '';
  security.polkit.enable = true;

  # MARK: Hardware

  # turn off the mic LEDs because it doesn't work
  systemd.services.configure-mic-led = rec {
    wantedBy = [ "sound.target" ];
    after = wantedBy;
    serviceConfig.Type = "oneshot";
    script = ''
      echo off > /sys/class/sound/ctl-led/mic/mode
    '';
  };

  # monitor brightness
  hardware.i2c.enable = true;
  boot.kernelModules = [ "i2c-dev" ];

  # Fingerprint
  services.fprintd.enable = true;

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  programs.mtr.enable = true;

  # Overrides of remote policy
  environment.etc."opt/chrome/policies/managed/policies.json".text = builtins.toJSON {
    "DeveloperToolsAvailability" = 1; # Allow devtools
    "ExtensionInstallBlocklist" = [ ];
    "URLBlocklist" = [ ];
    "WebAppInstallForceList" = [ ];
    "DisableSafeBrowsingProceedAnyway" = false;
    "BlockExternalExtensions" = false;
    "ExtensionDeveloperModeSettings" = 0;
    "AllowDinosaurEasterEgg" = true; # yesssss
  };
  environment.etc."opt/chrome/policies/managed/extension-policy.json".text = builtins.toJSON {
    # Disable extensions that are forced by remote policy
    # Remote monitoring eats RAM and I think it's broken on non-ChromeOS :)
    ExtensionSettings = {
      "ibcjhamgmcmblefjenjobbidlcddgene" = {
        # GAT Shield
        installation_mode = "blocked";
        blocked_install_message = "Disabled by local policy set by the system administrator.";
      };
      "iahekggepbehdlnnhokkdanidllknnip" = {
        # GAT Teacher Assist
        installation_mode = "blocked";
        blocked_install_message = "Disabled by local policy set by the system administrator.";
      };
      "djpknfecbncogekjnjppojlaipeobkmo" = {
        # LockDown Browser: AP Classroom Edition
        # (doesn't work on non-ChromeOS devices anyways)
        installation_mode = "blocked";
        blocked_install_message = "Disabled by local policy set by the system administrator.";
      };
      "fnifdkggkcjiaahokngjoajgpboaaojb" = {
        # Google Docs Exam Environment
        installation_mode = "blocked";
        blocked_install_message = "Disabled by local policy set by the system administrator.";
      };
    };
  };

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "25.05"; # Did you read the comment?

}
