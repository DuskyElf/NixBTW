# Scrobbling on the homelab: multi-scrobbler watches listening activity and
# scrobbles every play to teal.fm.
#
# Sources: WebScrobbler (the browser extension posts YouTube Music, and any
# other site, to /api/webscrobbler) and, optionally, native YouTube Music
# history polling. Clients: teal.fm, which stores listens as ATProto records
# under the Atmosphere account, so auth is a Bluesky app password, not OAuth.
#
# Secrets live in ~/.config/multi-scrobbler/secrets.env, mode 0600, which the
# activation seeds from secrets.env.example and never overwrites. The unit
# reads it through EnvironmentFile, so no credential ever enters the store;
# the example template carries only empty values and component IDs. After
# editing the file, `systemctl --user restart multi-scrobbler`.
#
# One-time setup on the homelab, after the first switch with this module:
#   1. Fill TEALFM_IDENTIFIER (the full handle, you.bsky.social) and
#      TEALFM_APP_PW (Bluesky Settings -> Privacy and Security -> App
#      passwords) in ~/.config/multi-scrobbler/secrets.env and restart the
#      service. The dashboard at http://homelab:9078 shows the teal.fm client
#      authenticated.
#   2. In the WebScrobbler extension on the laptop: Settings -> Accounts ->
#      Add Webhook, API URL http://homelab:9078/api/webscrobbler, any app name,
#      then reload the extension. Plays from the YouTube Music tab arrive as
#      the webscrobbler source. The short MagicDNS name resolves wherever the
#      laptop's tailscale runs; the full tailnet name works too. Browser
#      caveat: Firefox (and Zen, which is Firefox-based) only allows webhook
#      URLs that are FQNs, localhost, or 127.0.0.1, so if the YTM tab lives in
#      Zen the POST is silently blocked; use a Chromium tab for YouTube Music
#      instead. Once the extension's Connectors tab confirms the site label
#      (YouTube Music), set WS_WHITELIST to it in secrets.env, or plain
#      YouTube watches scrobble too.
#   3. Native YouTube Music polling is off (YTM_ENABLE=false): its cookie auth
#      is unofficial and breaks when Google changes the site. To try it, get a
#      cookie from an incognito music.youtube.com session, set YTM_COOKIE and
#      YTM_ENABLE=true in secrets.env, and restart. Leave it off while the
#      extension covers the same plays, or each play scrobbles twice.
#
# The service starts at boot: this host enables linger, so the user manager
# runs with nobody logged in. The database (ms.db) and anything configured
# through the dashboard persist in CONFIG_DIR beside the env file; the
# dashboard opens straight onto client status with no login (probed on 0.19.2).
#
# Versions: the package comes from nixpkgs-unstable-small-daily, which moves daily in this
# host's dailyUpdate.pins, so the daily run moves it by itself. The assertion
# below is the floor that fails the switch if the pin ever drifts older than
# the teal.fm client.
{
  config,
  lib,
  pkgs,
  pkgs-unstable-small-daily,
  hostConfig,
  ...
}:
let
  # Listened to on every interface; the firewall (system.nix) lets only the
  # tailnet reach it, the same policy as this host's sshd on the laptop.
  port = 9078;
  package = pkgs-unstable-small-daily.multi-scrobbler;
  configDir = "${config.xdg.configHome}/multi-scrobbler";
  secretsFile = "${configDir}/secrets.env";
in
{
  assertions = [
    {
      assertion = lib.versionAtLeast package.version "0.19.2";
      message = "multi-scrobbler predates the teal.fm client; move nixpkgs-unstable-small-daily with `tack update nixpkgs-unstable-small-daily`";
    }
  ];

  home.packages = [ package ];

  systemd.user.services.multi-scrobbler = {
    Unit = {
      Description = "Scrobble listening activity to teal.fm";
      # A boot where tailscaled is slower than the user manager must keep
      # retrying rather than give up at systemd's five starts per 300 s.
      StartLimitIntervalSec = 0;
    };
    Service = {
      Type = "simple";
      Environment = [
        "PORT=${toString port}"
        "CONFIG_DIR=${configDir}"
        "DATA_DIR=${configDir}"
        "TZ=${hostConfig.timeZone}"
        # What the extension and the logs call this instance. Plain http: the
        # tailnet already encrypts the path, and nothing here uses OAuth, so
        # no callback URL depends on it.
        "BASE_URL=http://${hostConfig.hostName}:${toString port}"
      ];
      # The dash makes the first start, before the activation below has seeded
      # the template, behave like an unconfigured instance instead of failing.
      EnvironmentFile = "-${secretsFile}";
      # tailscaled is a system service with no ordering edge into the user
      # manager, so gate on it being answerable.
      ExecStartPre = "${pkgs.tailscale}/bin/tailscale status";
      ExecStart = "${package}/bin/multi-scrobbler";
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Seed the env template once, after linkGeneration and before the systemd
  # reload, so the first switch starts the service with the file already
  # there. A file the user filled in is never touched: credentials are theirs,
  # not the template's.
  home.activation.multiScrobblerSecrets =
    config.lib.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        run ${./seed-secrets.sh} ${lib.escapeShellArg secretsFile} ${./secrets.env.example}
      '';
}
