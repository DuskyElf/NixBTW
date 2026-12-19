# Minecraft Bedrock Dedicated Server for play over Tailscale only. The
# phone on the other end reaches this laptop's tailnet address on UDP
# 19132 and nothing else, so the firewall below opens that port on the
# Tailscale interface and never in the global allowedUDPPorts. The
# server binds all interfaces itself and has no setting that scopes it
# to one interface, so the firewall is the boundary. This is the same
# shape as the Orca listener rule in hosts/asus/system.nix (TCP 6768 on
# the Tailscale interface only). The Tailscale grant that lets her
# account reach this port is a separate step in the Tailscale admin
# console. This module does not touch the tailnet policy.
#
# Importing this module turns the server on (services.minecraft-bedrock
# defaults to enabled here, the way apps/tailscale.nix enables
# tailscaled on import). A host opts out with enable = false.
#
# State lives in /var/lib/minecraft-bedrock: server.properties (seeded
# from the options below on every start, so edit the options, not the
# file), allowlist.json (seeded empty from the package on first start),
# console-in (a named pipe that carries console commands to the
# server, see the unit below), and worlds/<level-name>/ for the world
# itself. The pack directories the wrapper links into that directory
# point into the store.
#
# Import a world exported from a phone as a .mcworld file (a zip holding
# level.dat at its root). The file arrives in ~/Downloads by USB. Keep
# the original .mcworld file in Downloads untouched as a backup, and
# unzip a copy of its contents into the level folder. This module puts
# unzip in the system packages when enabled, so the command below is
# there after activation. The level folder is 0750 and owned by the
# service user, so the owner has no write access into it. Unzip runs
# under sudo, then sudo chown puts the extracted root owned files
# under minecraft-bedrock:minecraft-bedrock:
#
#   sudo systemctl stop minecraft-bedrock
#   sudo install -d -o minecraft-bedrock -g minecraft-bedrock -m 0750 \
#     /var/lib/minecraft-bedrock/worlds/DuskyRose
#   sudo unzip -o ~/Downloads/DuskyRose.mcworld \
#     -d /var/lib/minecraft-bedrock/worlds/DuskyRose
#   sudo chown -R minecraft-bedrock:minecraft-bedrock \
#     /var/lib/minecraft-bedrock/worlds/DuskyRose
#   sudo systemctl start minecraft-bedrock
#
# DuskyRose is the default level-name below, so the import lands in
# worlds/DuskyRose with no renaming.
#
# If the zip holds a top level folder instead of level.dat at its root,
# move that folder's contents up one level before starting, so
# level.dat sits directly in worlds/<level-name>/.
#
# Backup is a copy of the state directory with the server stopped, so
# no world file changes under the copy. NixOS does not create
# /var/backups, so create it first. Stop the server first. Stopping
# sends the server its stop command through console-in (see the unit
# below), and the server saves the world and exits itself. Tested
# 2026-12-19 with the built package: the log shows Server stop
# requested, Stopping server, and Quit correctly, and the exit
# status is 0. The untouched .mcworld in Downloads stays the clean
# fallback.
#
#   sudo systemctl stop minecraft-bedrock
#   sudo install -d -m 0755 /var/backups
#   sudo cp -a /var/lib/minecraft-bedrock /var/backups/minecraft-bedrock-<date>
#   sudo systemctl start minecraft-bedrock
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.minecraft-bedrock;

  dataDir = "/var/lib/minecraft-bedrock";

  package = pkgs.callPackage ./package.nix { };

  bool = lib.boolToString;

  # One option per line, in the order the upstream file uses. The server
  # exits at startup when server.properties is missing, so the unit
  # copies this file into the state directory before every start.
  serverProperties = pkgs.writeText "minecraft-bedrock-server.properties" (
    lib.concatLines [
      "server-name=${cfg.serverName}"
      "gamemode=${cfg.gamemode}"
      "difficulty=${cfg.difficulty}"
      "allow-cheats=${bool cfg.allowCheats}"
      "max-players=${toString cfg.maxPlayers}"
      "online-mode=${bool cfg.onlineMode}"
      # The upstream default is true with an empty allowlist, which
      # refuses every player. The tailnet grant is the boundary here,
      # so the default stays off and a host turns it on deliberately.
      "allow-list=${bool cfg.allowList}"
      "level-name=${cfg.levelName}"
      "server-port=${toString cfg.port}"
      # The upstream default is true, which also binds the UDP 7551
      # LAN discovery listener. The firewall blocks that port, and
      # this turns the listener off at the source.
      "enable-lan-visibility=false"
    ]
  );
in
{
  options.services.minecraft-bedrock = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Run the Minecraft Bedrock dedicated server. True by default in
        this module, so importing it is the opt-in, the way
        apps/tailscale.nix enables tailscaled on import. Set false to
        keep the module imported but stop the server.
      '';
    };

    levelName = lib.mkOption {
      type = lib.types.str;
      default = "DuskyRose";
      description = "The world folder name under worlds/ in the state directory. An imported .mcworld unzips into this folder.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 19132;
      description = "The UDP port in server.properties (server-port). Opened on the Tailscale interface only.";
    };

    serverName = lib.mkOption {
      type = lib.types.str;
      default = "Dedicated Server";
      description = "server-name in server.properties.";
    };

    gamemode = lib.mkOption {
      type = lib.types.enum [
        "survival"
        "creative"
        "adventure"
      ];
      default = "survival";
      description = "gamemode for new players.";
    };

    difficulty = lib.mkOption {
      type = lib.types.enum [
        "peaceful"
        "easy"
        "normal"
        "hard"
      ];
      default = "easy";
      description = "World difficulty.";
    };

    allowCheats = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "allow-cheats in server.properties. Commands stay off by default.";
    };

    maxPlayers = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = "max-players in server.properties.";
    };

    onlineMode = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "online-mode in server.properties. Players authenticate with Xbox Live.";
    };

    allowList = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        allow-list in server.properties. When true, only accounts in
        the state directory's allowlist.json may join. Off by default
        because the shipped list is empty and would refuse everyone.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # The import steps in the header unzip a .mcworld by hand, and no
    # unzip ships in the default system profile, so install it here.
    environment.systemPackages = [ pkgs.unzip ];

    users.users.minecraft-bedrock = {
      isSystemUser = true;
      group = "minecraft-bedrock";
      home = dataDir;
      createHome = false;
      description = "Minecraft Bedrock dedicated server";
    };

    users.groups.minecraft-bedrock = { };

    systemd.services.minecraft-bedrock = {
      description = "Minecraft Bedrock dedicated server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      # In online mode the server waits about 60 seconds for the
      # Minecraft services at startup. If that connection fails, it
      # logs Could not connect to Minecraft services and stops
      # itself. The TLS check on that connection needs a CA bundle.
      # Point the server at the store bundle through SSL_CERT_FILE
      # instead of whatever default path the binary finds. Tested
      # 2026-12-19: with this variable set to a CA bundle the
      # connection succeeds and the server starts, and without one
      # in an environment with no bundle at the default path the
      # connection fails and the server stops after about 62 seconds
      # with exit status 3.
      environment.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

      serviceConfig = {
        # The server reads console commands from stdin for its whole
        # life, and systemd would otherwise give it /dev/null. The
        # unit feeds stdin from the console-in fifo in the state
        # directory. ExecStartPre creates the fifo when it is absent.
        # ExecStart starts a sleep infinity writer in the background,
        # which holds the fifo open for writing, then replaces the
        # shell with the server reading from it. Opening the fifo for
        # reading waits for that writer, so the two starts pair up.
        # ExecStop writes stop into the fifo and the server saves the
        # world and exits itself. The sleep writer dies with the unit,
        # because systemd cleans up the whole control group on stop.
        # Tested 2026-12-19 outside systemd with the built package:
        # the server stayed up past 3 minutes, a stop written to the
        # fifo logged Server stop requested, Stopping server, and
        # Quit correctly, and the exit status was 0. A second start
        # reusing the same fifo also worked.
        ExecStartPre = "${pkgs.bash}/bin/bash -c '${pkgs.coreutils}/bin/cp -f ${serverProperties} server.properties; if [ ! -e allowlist.json ]; then ${pkgs.coreutils}/bin/cp ${package}/share/bedrock-server/allowlist.json allowlist.json; ${pkgs.coreutils}/bin/chmod 0644 allowlist.json; fi; if [ ! -p console-in ]; then ${pkgs.coreutils}/bin/mkfifo console-in; fi'";
        ExecStart = "${pkgs.bash}/bin/bash -c '${pkgs.coreutils}/bin/sleep infinity > ${dataDir}/console-in & exec ${package}/bin/bedrock_server < ${dataDir}/console-in'";
        ExecStop = "${pkgs.bash}/bin/bash -c 'echo stop > ${dataDir}/console-in'";
        TimeoutStopSec = "30s";
        WorkingDirectory = dataDir;
        User = "minecraft-bedrock";
        Group = "minecraft-bedrock";
        StateDirectory = "minecraft-bedrock";
        StateDirectoryMode = "0750";
        Restart = "on-failure";
        RestartSec = "5s";
        # No KillSignal override. Tested 2026-12-19: SIGINT and SIGTERM
        # both kill 1.26.71.1 at once with no save log, so SIGINT buys
        # nothing over the systemd default SIGTERM. Signals are only
        # the fallback if the stop command above gets no reply within
        # TimeoutStopSec.
        # ExecStartPre above also seeds the generated properties and,
        # on first start only, an editable copy of the empty shipped
        # allowlist. It runs in the state directory as the service
        # user, so the files stay owned by it. The store copy is mode
        # 0444, so chmod the allowlist copy after seeding it or the
        # service user cannot edit it.
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ dataDir ];
      };
    };

    # Bedrock binds all interfaces itself, so the firewall is the
    # boundary, the same note as the Orca listener in
    # hosts/asus/system.nix. UDP 19132 on the Tailscale interface only,
    # never in the global allowedUDPPorts, so a LAN client gets no
    # listener.
    networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedUDPPorts =
      lib.mkIf config.services.tailscale.enable
        [ cfg.port ];
  };
}
