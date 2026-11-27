# Wildcard DNS for local development domains, and the one sysctl the edge needs.
#
# Import from configuration.nix and rebuild. This is the only system-level
# change wt asks for, it is made once per *project* domain rather than per
# branch, and `address=` matches at any depth — so one line covers both
# `api.my-app.dev` and `feat-foo.api.my-app.dev`.
#
# NetworkManager's own dnsmasq is used rather than a separate resolver because
# NM already owns /etc/resolv.conf on this machine and systemd-resolved is
# inactive; this makes it read the drop-in below and point resolv.conf at
# itself. /etc/hosts could not do this job at all: it has no wildcards, which
# is the whole reason a branch needed a manual entry before.
{
  networking.networkmanager.dns = "dnsmasq";

  environment.etc."NetworkManager/dnsmasq.d/wt-wildcard.conf".text = ''
    address=/my-app.dev/127.0.0.1
  '';

  # Caddy runs as your user, not root, so it needs permission to bind :443.
  # Without this the edge fails to start and every URL simply refuses to connect.
  boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 0;
}
