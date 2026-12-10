{ pkgs, ... }: {
  # taken from https://github.com/NixOS/nixpkgs/blob/nixos-25.11/nixos/modules/profiles/hardened.nix
  security.lockKernelModules = true;
  security.protectKernelImage = true;
  security.forcePageTableIsolation = true;
  security.unprivilegedUsernsClone = true;

  security.apparmor.enable = true;
  security.apparmor.killUnconfinedConfinables = true;

  boot.kernelParams = [
    # Don't merge slabs
    "slab_nomerge"

    # Enable page allocator randomization
    "page_alloc.shuffle=1"

    # Disable debugfs
    "debugfs=off"
  ];

  systemd.coredump.enable = false;

  security.sudo.enable = false;

  # reduce local privilege-escalation surface (CVE-2026-136270).
  security.wrappers = {
    su.enable = false;
    sg.enable = false;
    newgrp.enable = false;
    mount.enable = false;
    umount.enable = false;
    fusermount.enable = false;
    fusermount3.enable = false;
    newuidmap.enable = false;
    newgidmap.enable = false;
  };

  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1; # TODO why is it here by default, for VPN only?
    "kernel.core_pattern" = "|${pkgs.coreutils}/bin/false"; # Ignore coredumps
    "kernel.yama.ptrace_scope" = "3"; # Disable ptrace()
    "kernel.io_uring_disabled" = "2"; # io_uring has huge attack surface and is not used by any module in SelfPrivacy.

    "dev.tty.ldisc_autoload" = "0";

    "kernel.kexec_load_disabled" = "1";
    "kernel.unprivileged_bpf_disabled" = "1"; # Only systemd uses eBPF.
    "kernel.kptr_restrict" = "2"; # Hide kernel pointer locations.

    "vm.unprivileged_userfaultfd" = "0"; # Reduce attack surface

    # https://www.anthropic.com/research/discovering-vulnerabilities-with-claude#5-zero-click-remote-code-execution-in-linux
    "net.mptcp.enabled" = "0";
    "net.ipv4.tcp_migrate_req" = "0";
  };

  # https://github.com/NixOS/nixpkgs/commit/16ac0cd8f4ebfa760f843348bb8c6d5037ea0333
  security.pki.caCertificateBlacklist = [
    # CVE-2026-111943
    "Comodo AAA Services root"
  ];
}
