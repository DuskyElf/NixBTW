{
  config,
  hostConfig,
  pkgs,
  jail,
  lib,
  ...
}:
let
  home = config.home.homeDirectory;
in
{
  programs.git = {
    enable = true;
  }
  // lib.optionalAttrs (hostConfig.user.git.signingKey != null) {
    signing = {
      key = hostConfig.user.git.signingKey;
      format = "ssh";
      signByDefault = true;
    };
  }
  // {
    settings = {
      user = {
        name = hostConfig.user.git.name;
        email = hostConfig.user.git.email;
      };
      init.defaultBranch = "main";
      gpg.ssh.allowedSignersFile = "${home}/.ssh/allowed_signers";
    };
  };

  home.packages = [
    # Plain upstream gh under the jail wrapper, so it substitutes from cache
    # instead of relinking locally. The jail layer's add-pkg-deps puts git on
    # the jailed PATH, which is what gh shells out to at run time.
    (jail "gh" pkgs.github-cli
      (
        c: with c; [
          network
          mount-cwd
          (xdg-app home "gh")
          (add-pkg-deps [ pkgs.git ])
        ]
      )
    )
    (jail "worktrunk" pkgs.worktrunk (
      c: with c; [
        (readwrite "${home}/Projects")
        (add-pkg-deps [ pkgs.git ])
        (xdg-app home "worktrunk")
      ]
    ))
  ];
}
