{
  config,
  lib,
  pkgs,
  ...
}:

let
  uplink = config.eltoro.egress.uplink;

  egressAllowedDomains = [
    "discord.com"
    "discord.gg"
    "discordapp.com"
    "discordapp.net"
    "discord.media"
    "gateway.discord.gg"
    "cdn.discordapp.com"
    "github.com"
    "api.github.com"
    "codeload.github.com"
    "raw.githubusercontent.com"
    "objects.githubusercontent.com"
    "registry.npmjs.org"
    "cache.nixos.org"
    "channels.nixos.org"
    "tarballs.nixos.org"
    "exa.ai"
    "api.exa.ai"
    "deduce.fun"
    "opencode.ai"
    "api.opencode.ai"
  ];
  egressAllowedCidrs = [
    "140.82.112.0/20"
    "143.55.64.0/20"
    "185.199.108.0/22"
    "192.30.252.0/22"
    "162.159.128.0/17"
    "151.101.0.0/16"
    "146.75.0.0/16"
    "199.232.0.0/16"
    "172.65.0.0/16"
    "172.66.32.0/19"
  ];

  egressAllowlistRefresh = pkgs.writeShellScript "egress-allowlist-refresh" ''
    set -euo pipefail
    ${pkgs.ipset}/bin/ipset create egress-allowed hash:net family inet timeout 7200 -exist 2>/dev/null || true
    for d in ${lib.concatStringsSep " " egressAllowedDomains}; do
      ( ${pkgs.getent}/bin/getent ahostsv4 "$d" 2>/dev/null || true ) |
        ${pkgs.gawk}/bin/awk '{print $1}' | ${pkgs.coreutils}/bin/sort -u |
        while read -r ip; do
          ${pkgs.ipset}/bin/ipset add egress-allowed "$ip" -exist
        done
    done
    for c in ${lib.concatStringsSep " " egressAllowedCidrs}; do
      ${pkgs.ipset}/bin/ipset add egress-allowed "$c" -exist
    done
  '';

  chain = "hermes-egress";
  closed = "${chain}-closed";
  # Append the new catch-all before deleting the old one, so one is in force at every moment.
  closeFence = ''
    for ipt in iptables ip6tables; do
      $ipt -w -N ${closed} 2>/dev/null || true
      stale=$($ipt -w -S ${closed} | grep -c '^-A' || true)
      $ipt -w -A ${closed} ! -o lo -m conntrack ! --ctstate ESTABLISHED,RELATED -m owner --uid-owner hermes -j REJECT
      $ipt -w -A ${closed} ! -o lo -m conntrack ! --ctstate ESTABLISHED,RELATED -m owner --gid-owner nixbld -j REJECT
      for _ in $(seq "$stale"); do $ipt -w -D ${closed} 1; done
      $ipt -w -C OUTPUT -j ${closed} 2>/dev/null || $ipt -w -I OUTPUT -j ${closed}
    done
  '';
  openFence = ''
    for ipt in iptables ip6tables; do
      while $ipt -w -D OUTPUT -j ${closed} 2>/dev/null; do :; done
      $ipt -w -F ${closed} 2>/dev/null || true
      $ipt -w -X ${closed} 2>/dev/null || true
    done
  '';
  removeRules = ''
    for ipt in iptables ip6tables; do
      while $ipt -w -D OUTPUT -j ${chain} 2>/dev/null; do :; done
      $ipt -w -F ${chain} 2>/dev/null || true
      $ipt -w -X ${chain} 2>/dev/null || true
    done
  '';
in
{
  options.eltoro.egress = {
    uplink = lib.mkOption {
      type = lib.types.str;
      default = "eth0";
      description = "Interface carrying hermes' internet egress. NixOS test VMs need eth1.";
    };
    checkHooked = lib.mkOption {
      type = lib.types.path;
      readOnly = true;
      description = "Run as root; exits non-zero unless ${chain} is hooked into OUTPUT in both address families.";
      default = pkgs.writeShellScript "egress-check-hooked" ''
        for ipt in iptables ip6tables; do
          if ! ${config.networking.firewall.package}/bin/$ipt -w -C OUTPUT -j ${chain}; then
            echo "$ipt: OUTPUT does not jump to ${chain}; refusing to start unfenced" >&2
            exit 1
          fi
        done
      '';
    };
  };

  config = {
    assertions = [
      {
        assertion =
          (config.nix.settings.build-users-group or "nixbld") == "nixbld"
          && !(config.nix.settings.auto-allocate-uids or false)
          && lib.all (
            line:
            builtins.match "[[:space:]]*(extra-)?(build-users-group|auto-allocate-uids)[[:space:]]*=.*" line
            == null
          ) (lib.splitString "\n" config.nix.extraOptions);
        message = "eltoro's egress fence finds Nix builds by group nixbld: keep build-users-group at nixbld and auto-allocate-uids off, and set neither in nix.extraOptions.";
      }
    ];

    networking.firewall = {
      # Hook the chain into OUTPUT last, so a half-filled one is never live.
      extraCommands = ''
        ${closeFence}
        ${removeRules}
        ${pkgs.ipset}/bin/ipset create egress-allowed hash:net family inet timeout 7200 -exist 2>/dev/null || true
        iptables  -w -N ${chain}
        ip6tables -w -N ${chain}
        for ipt in iptables ip6tables; do
          $ipt -w -A ${chain} -m owner ! --uid-owner hermes -m owner ! --gid-owner nixbld -j ACCEPT
          $ipt -w -A ${chain} -o lo -j ACCEPT
          $ipt -w -A ${chain} -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
        done
        iptables  -w -A ${chain} -o tailscale0 -d 100.100.100.100 -p udp -m udp --dport 53 -j ACCEPT
        iptables  -w -A ${chain} -o tailscale0 -d 100.100.100.100 -p tcp -m tcp --dport 53 -j ACCEPT
        iptables  -w -A ${chain} -o ${uplink} -m set --match-set egress-allowed dst -j ACCEPT
        iptables  -w -A ${chain} -j REJECT --reject-with icmp-admin-prohibited
        ip6tables -w -A ${chain} -j REJECT --reject-with icmp6-adm-prohibited
        iptables  -w -A OUTPUT -j ${chain}
        ip6tables -w -A OUTPUT -j ${chain}
        ${openFence}
      '';
      extraStopCommands = ''
        ${closeFence}
        ${removeRules}
      '';
    };

    systemd.services.egress-allowlist = {
      description = "Refresh hermes egress ip allowlist";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = egressAllowlistRefresh;
      };
    };
    systemd.timers.egress-allowlist = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = "5min";
      };
    };
  };
}
