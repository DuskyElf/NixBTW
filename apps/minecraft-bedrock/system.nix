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
# and worlds/<level-name>/ for the world itself. The pack directories
# the wrapper links into that directory point into the store.
#
# Import a world exported from a phone as a .mcworld file (a zip holding
# level.dat at its root). The file arrives in ~/Downloads by USB. Keep
# the original .mcworld file in Downloads untouched as a backup, and
# unzip a copy of its contents into the level folder:
#
#   sudo systemctl stop minecraft-bedrock
#   sudo mkdir -p "/var/lib/minecraft-bedrock/worlds/DuskyRose"
#   sudo -u minecraft-bedrock unzip -o /home/duskyelf/Downloads/DuskyRose.mcworld \
#     -d "/var/lib/minecraft-bedrock/worlds/DuskyRose"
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
# no world file changes under the copy:
#
#   sudo systemctl stop minecraft-bedrock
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

      serviceConfig = {
        ExecStart = "${package}/bin/bedrock_server";
        WorkingDirectory = dataDir;
        User = "minecraft-bedrock";
        Group = "minecraft-bedrock";
        StateDirectory = "minecraft-bedrock";
        StateDirectoryMode = "0750";
        Restart = "on-failure";
        RestartSec = "5s";
        # Seed the generated properties and, on first start only, an
        # editable copy of the empty shipped allowlist. Both run in the
        # state directory as the service user, so the files stay owned
        # by it and an import under sudo -u can replace the world.
        ExecStartPre = "${pkgs.bash}/bin/bash -c '${pkgs.coreutils}/bin/cp -f ${serverProperties} server.properties; if [ ! -e allowlist.json ]; then ${pkgs.coreutils}/bin/cp ${package}/share/bedrock-server/allowlist.json allowlist.json; fi'";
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
