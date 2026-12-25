# Tailscale-only Bedrock server (ADR 0015): the server binds all interfaces
# and cannot scope to one, so the firewall on the Tailscale interface is the
# boundary; importing enables it. State in /var/lib/minecraft-bedrock, with
# server.properties seeded from the options below on every start.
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

  # Seeded into the state dir before every start; the server exits without it.
  serverProperties = pkgs.writeText "minecraft-bedrock-server.properties" (
    lib.concatLines [
      "server-name=${cfg.serverName}"
      "gamemode=${cfg.gamemode}"
      "difficulty=${cfg.difficulty}"
      "allow-cheats=${bool cfg.allowCheats}"
      "max-players=${toString cfg.maxPlayers}"
      "online-mode=${bool cfg.onlineMode}"
      # Off: the shipped empty allowlist would refuse everyone (ADR 0015).
      "allow-list=${bool cfg.allowList}"
      "level-name=${cfg.levelName}"
      "server-port=${toString cfg.port}"
      # Off: kills the UDP 7551 LAN discovery listener at the source.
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
    # For the manual .mcworld import (ADR 0015); not in the default profile.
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

      # Online-mode TLS check needs a CA bundle; without it the server
      # stops itself after ~62s, exit 3 (ADR 0015).
      environment.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

      serviceConfig = {
        # stdin is the console-in fifo: ExecStartPre seeds properties and
        # the fifo, a sleep writer holds it open so the server's read pairs,
        # and ExecStop polls $MAINPID until gone, keeping systemd in the
        # ExecStop phase while the server saves (ADR 0015).
        ExecStartPre = "${pkgs.bash}/bin/bash -c '${pkgs.coreutils}/bin/cp -f ${serverProperties} server.properties; if [ ! -e allowlist.json ]; then ${pkgs.coreutils}/bin/cp ${package}/share/bedrock-server/allowlist.json allowlist.json; ${pkgs.coreutils}/bin/chmod 0644 allowlist.json; fi; if [ -e console-in ] && [ ! -p console-in ]; then ${pkgs.coreutils}/bin/rm -f console-in; fi; if [ ! -p console-in ]; then ${pkgs.coreutils}/bin/mkfifo console-in; fi'";
        ExecStart = "${pkgs.bash}/bin/bash -c '${pkgs.coreutils}/bin/sleep infinity > ${dataDir}/console-in & exec ${package}/bin/bedrock_server < ${dataDir}/console-in'";
        ExecStop = "${pkgs.bash}/bin/bash -c 'echo stop > ${dataDir}/console-in; for i in $(${pkgs.coreutils}/bin/seq 1 250); do if ! kill -0 $MAINPID 2>/dev/null; then exit 0; fi; ${pkgs.coreutils}/bin/sleep 0.1; done; exit 1'";
        TimeoutStopSec = "30s";
        WorkingDirectory = dataDir;
        User = "minecraft-bedrock";
        Group = "minecraft-bedrock";
        StateDirectory = "minecraft-bedrock";
        StateDirectoryMode = "0750";
        Restart = "on-failure";
        RestartSec = "5s";
        # No KillSignal override: signals kill with no save (ADR 0015). The
        # allowlist copy is chmodded after seeding; the store copy is 0444.
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ dataDir ];
      };
    };

    # Tailscale interface only, never global allowedUDPPorts (ADR 0015).
    networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedUDPPorts =
      lib.mkIf config.services.tailscale.enable
        [ cfg.port ];
  };
}
