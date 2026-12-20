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
    (jail "gh"
      (pkgs.github-cli.overrideAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.makeWrapper ];
        postInstall = (old.postInstall or "") + ''
          wrapProgram "$out/bin/gh" \
            --prefix PATH : "${pkgs.git}/bin" \
            --prefix LD_LIBRARY_PATH : "${pkgs.git}/lib"
        '';
      }))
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
