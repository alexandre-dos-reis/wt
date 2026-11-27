# The edge as a *lingering* user service, which is what makes it set-and-forget.
#
# Nothing here is specific to wt: it supervises a caddy that reads
# ~/.config/caddy/Caddyfile, and wt registers a project by writing one file into
# that directory's conf.d. Keep it that way, so a machine config never has to
# know which projects exist.
#
# ## Why not `services.caddy`
#
# A system service runs as the `caddy` user, and each of these is disqualifying
# on its own:
#
#  - It cannot reach the sockets. Per-checkout proxies run as you and bind under
#    $XDG_RUNTIME_DIR, which is mode 0700 and yours, so another user cannot even
#    traverse it. Caddy also creates its sockets mode 0200, so sharing the
#    directory is not enough either — every project would have to bind with an
#    explicit `|0660` and share a group with `caddy`.
#  - It mints certificates from a different authority. Caddy's local CA lives in
#    its data directory, so a system service's root is under /var/lib/caddy
#    rather than the one you have already trusted, and it does not exist until
#    Caddy has run once — so adopting it costs a re-export and two rebuilds.
#  - It buys nothing. `linger` is the only thing that was wanted from it.
{
  pkgs,
  username ? "alex",
  ...
}: {
  environment.systemPackages = [pkgs.caddy];

  systemd.user.services.caddy = {
    description = "Caddy (local development reverse proxy)";
    wantedBy = ["default.target"];
    after = ["network.target"];

    # Not a store path: projects add themselves by writing into conf.d, and an
    # empty or missing glob is only a warning — so this comes up cleanly on a
    # machine where no project has registered yet.
    preStart = ''
      mkdir -p "$HOME/.config/caddy/conf.d"
      [ -e "$HOME/.config/caddy/Caddyfile" ] || cat > "$HOME/.config/caddy/Caddyfile" <<'EOF'
      {
      	admin localhost:2019
      }
      import conf.d/*.caddy
      EOF
    '';

    serviceConfig = {
      ExecStart = "${pkgs.caddy}/bin/caddy run --config %h/.config/caddy/Caddyfile";
      # `caddy reload` is an admin-API client, so this needs no privilege and
      # drops no connections.
      ExecReload = "${pkgs.caddy}/bin/caddy reload --config %h/.config/caddy/Caddyfile";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };

  # Without this a user manager starts at first login and stops at the last
  # logout — "set, and lose it on reboot". This is what starts the service at
  # boot with no session open.
  users.users.${username}.linger = true;

  # Caddy binds :443 as your user, not root.
  boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 0;
}
