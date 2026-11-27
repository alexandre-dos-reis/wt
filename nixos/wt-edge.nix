# The edge as a user service, so it survives a reboot and a logout.
#
# A *user* service rather than NixOS's `services.caddy` for one reason that
# matters: the data directory is then your own, so the internal CA is the one
# `caddy trust` already reaches and any certificate already trusted on this
# machine keeps working. A system service keeps its CA in /var/lib/caddy and
# needs it copied out plus `security.pki.certificateFiles` plumbing, with a
# chicken-and-egg on the first rebuild.
#
# `wt init` starts the edge on demand, so this file is only about permanence.
{ pkgs, ... }:
{
  systemd.user.services.wt-edge = {
    description = "wt edge: TLS and hostname routing for local development";
    wantedBy = [ "default.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.caddy}/bin/caddy run --config %h/.config/wt/Caddyfile";
      ExecReload = "${pkgs.caddy}/bin/caddy reload --config %h/.config/wt/Caddyfile";
      Restart = "on-failure";
    };
  };
}
