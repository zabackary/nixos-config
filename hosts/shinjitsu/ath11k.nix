{ pkgs, ... }:
let
  # NOTE: this workaround was written by Claude Opus 5.5.
  #
  # Brings the QCNFA765 (ath11k_pci) Wi-Fi card up and makes sure it actually
  # initialized, reloading the module up to `maxTries` times if it didn't.
  #
  # Re-init failures show up in the kernel log as
  #   kworker: page allocation failure: order:8 ...
  #   ath11k_pci 0000:03:00.0: failed to init DP: -12
  #   ath11k_pci 0000:03:00.0: firmware crashed: MHI_CB_EE_RDDM
  # i.e. the driver can't get a 1 MiB physically-contiguous buffer because
  # memory is fragmented (typically after days of uptime). So before every
  # load we drop clean page cache and compact memory, which makes such
  # allocations much more likely to succeed, and retry if it still fails.
  ath11k-ensure = pkgs.writeShellApplication {
    name = "ath11k-ensure";
    runtimeInputs = with pkgs; [
      kmod
      coreutils
      util-linux
      libnotify
      gawk
    ];
    text = ''
      mode="''${1:-check}" # "load": load the module first; "check": only verify (handy for manual testing)
      maxTries=5
      waitSecs=15
      # Shown as the notification's app name so it's easy to trace back.
      appName="Wi-Fi helper (ath11k-resume-fix)"

      wifi_up() {
        local dev drv
        for dev in /sys/class/net/*; do
          [ -e "$dev/wireless" ] || continue
          drv="$(readlink -f "$dev/device/driver" 2>/dev/null || true)"
          [ "''${drv##*/}" = ath11k_pci ] && return 0
        done
        return 1
      }

      wait_for_wifi() {
        local i
        for ((i = 0; i < waitSecs; i++)); do
          wifi_up && return 0
          sleep 1
        done
        return 1
      }

      # Log how much contiguous memory the driver's order-8 (1 MiB) allocation
      # could use: free 1 MiB blocks, counting order-9/10 blocks as 2/4.
      log_frag() {
        awk -v when="$1" '
          $3 == "zone" { n = $13 + 2 * $14 + 4 * $15; total += n; zones = zones " " $4 "=" n }
          END { printf "free 1MiB blocks %s: %d (%s )\n", when, total, zones }
        ' /proc/buddyinfo >&2
      }

      defrag() {
        log_frag "before compaction"
        sync
        echo 1 > /proc/sys/vm/drop_caches || true
        echo 1 > /proc/sys/vm/compact_memory || true
        log_frag "after compaction"
      }

      load() {
        defrag
        modprobe ath11k_pci
      }

      reload() {
        # Removal can stall waiting on crashed firmware. The timeout only helps
        # if it's interruptible; if modprobe is stuck in the kernel (D state)
        # nothing short of a reboot will free it, same as doing this by hand.
        timeout 30 modprobe -r ath11k_pci || echo "modprobe -r timed out/failed" >&2
        sleep 1
        load
      }

      # Notify every logged-in graphical user. Each call replaces that user's
      # previous notification from this run, so there's only ever one on screen.
      declare -A notifIds=()
      notify() {
        local bus uid replace id
        for bus in /run/user/*/bus; do
          [ -S "$bus" ] || continue
          uid="$(basename "$(dirname "$bus")")"
          [ "$uid" -ge 1000 ] || continue
          replace=()
          if [ -n "''${notifIds[$uid]:-}" ]; then
            replace=(--replace-id="''${notifIds[$uid]}")
          fi
          id="$(runuser -u "$(id -un "$uid")" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
            notify-send --app-name="$appName" --print-id "''${replace[@]}" "$@" || true)"
          if [ -n "$id" ]; then
            notifIds[$uid]="$id"
          fi
        done
        return 0
      }

      if [ "$mode" = load ]; then
        load || true
      fi

      if wait_for_wifi; then
        echo "Wi-Fi is up"
        exit 0
      fi

      echo "ath11k_pci did not initialize; retrying" >&2

      for ((try = 1; try <= maxTries; try++)); do
        echo "Reload attempt $try/$maxTries" >&2
        # Critical + no timeout = stays on screen until replaced below.
        notify --urgency=normal --expire-time=0 --icon=network-wireless-disconnected \
          "Wi-Fi is taking a bit longer to start..." \
          "Trying again... ($try/$maxTries)"
        reload || true
        if wait_for_wifi; then
          echo "Wi-Fi is up after $try reload(s)"
          if [ "$try" -gt 1 ]; then
            notify --urgency=normal --icon=network-wireless "Wi-Fi has started" \
              "Took $try tries"
          else
            notify --urgency=normal --icon=network-wireless "Wi-Fi has started"
          fi
          exit 0
        fi
      done

      echo "ath11k_pci failed to initialize after $maxTries reloads" >&2
      notify --urgency=critical --expire-time=0 --icon=network-wireless-disconnected \
        "Wi-Fi failed to start" \
        "Try 'sudo modprobe -r ath11k_pci && sudo modprobe ath11k_pci' or reboot."
      exit 1
    '';
  };
in
{
  # There's a hardware (?) issue with the QCNFA765 network card in this laptop
  # that makes the system lock up after resuming from suspend using the default
  # ath11k_pci driver. The workaround is to disable the kernel module upon
  # suspend and re-enable it upon resume.
  systemd.services.ath11k-suspend-fix = {
    description = "Disable ath11k_pci on suspend";
    wantedBy = [ "suspend.target" ];
    before = [ "suspend.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.kmod}/bin/rmmod ath11k_pci";
    };
  };
  systemd.services.ath11k-resume-fix = {
    description = "Enable ath11k_pci on resume (with retries)";
    wantedBy = [ "suspend.target" ];
    after = [ "suspend.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${ath11k-ensure}/bin/ath11k-ensure load";
      TimeoutStartSec = "6min";
    };
  };
}
