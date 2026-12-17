# The agent repo's custom-tooling service, client and ssh tunnel. This
# wrapper only imports the module the agent repo ships, through the
# `agent` tack pin, and sets it from hostConfig. The pin fetches the agent
# repo from github at the locked rev, so every box and CI build the same
# module. Local agent edits take effect only after a push there and a tack
# update. Role host (homelab) runs the one service, role compute (asus)
# installs the client and the ssh tunnel to it.
{
  hostConfig,
  inputs,
  lib,
  ...
}:
{
  imports = [ inputs.agent.homeManagerModules.default ];

  services.custom-tooling = {
    enable = true;
    role = hostConfig.role;
    # The tunnel dials the homelab tailnet name, so a compute host works off
    # the LAN too. The ssh alias `homelab` stays on the LAN address on
    # purpose, as the recovery path when the tailnet is the thing that broke.
    remoteHost = lib.mkIf (hostConfig.role == "compute") "homelab.tail5dc115.ts.net";
    # The service gates on these three. The hand unit this module replaces
    # on homelab carried them, so the cutover keeps the Discord and
    # Telegram components on with the same guild. ZK_NOTEBOOK_DIR and the
    # socket dir already come from the module defaults.
    environment = lib.mkIf (hostConfig.role == "host") {
      DISCORD_GUILD_ID = "1579463152360497155";
      CUSTOM_TOOLING_DISCORD = "1";
      CUSTOM_TOOLING_TELEGRAM = "1";
      OPENPENCIL_SSH_TARGET = "duskyelf@asus";
    };
  };
}
