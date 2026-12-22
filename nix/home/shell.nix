{
  config,
  lib,
  pkgs,
  ...
}:
let
  diff2html = pkgs.callPackage ../pkgs/diff2html/default.nix { };
  GraphEasy = pkgs.callPackage ../pkgs/GraphEasy/default.nix { };
  litecli-tinted-style = pkgs.callPackage ../pkgs/litecli-tinted-style { };
  # Pygments discovers styles through package entry points on Python's search
  # path. Keep the stock litecli derivation and expose only our style to it.
  tinted-litecli = pkgs.writeShellScriptBin "litecli" ''
    export PYTHONPATH="${litecli-tinted-style}/${pkgs.python3.sitePackages}''${PYTHONPATH:+:$PYTHONPATH}"
    exec ${pkgs.litecli}/bin/litecli "$@"
  '';

  marked = pkgs.buildNpmPackage {
    pname = "marked";
    version = "v9.0.3";
    src = pkgs.fetchurl {
      url = "https://github.com/markedjs/marked/archive/refs/tags/v9.0.3.tar.gz";
      sha512 = "3hx9npd15nwcgbqcn63984q0kpsvipd9xm9dn29r5mfxap7433b2c62840vdxkdmkg8rp63pzrc53hy0d60lk1pnx6ixl1d4da0gill";
    };

    npmDepsHash = lib.fakeHash;
  };

  bunch = pkgs.writeShellScriptBin "bunch" (builtins.readFile ../../scripts/bunch.sh);

  system-xcrun = pkgs.writeShellScriptBin "system-xcrun" (
    builtins.readFile ../../scripts/system-xcrun
  );

  my-moreutils = pkgs.stdenv.mkDerivation rec {
    pname = "my-moreutils";
    version = "20231230";
    dontUnpack = true; # no source
    installPhase = ''
      mkdir -p $out/bin
      for prog in sponge vidir vipe ts; do
        ln -s ${pkgs.moreutils}/bin/$prog $out/bin/$prog
      done
    '';
  };

  record-my-session = pkgs.writeShellScriptBin "record-my-session" ''
    # Keeps a record of terminal input and output inside .terminal-logs by
    # default.
    mkdir -p $HOME/.terminal-logs
    # Tests for infinite recursion (SCRIPT is set by script).
    if test -z "$SCRIPT"; then
      if test -t 0; then
        script -a $HOME/.terminal-logs/script.$$.out && exit
      fi
    fi
  '';

  # ssh-with-env-pass = pkgs.writeShellScriptBin "ssh-with-env-pass" ''
  #   # You could add a function like this in your environment:
  #   # function ssh-to-host() {
  #   #   SSHPASS=$(cat ~/.host-password) ssh-with-env-pass host
  #   # }
  #   ${pkgs.sshpass}/bin/sshpass -e ${ssh-cmd} "$@"
  # '';
  # rsync-with-env-pass = pkgs.writeShellScriptBin "rsync-with-env-pass" ''
  #   rsync --rsh='${pkgs.sshpass}/bin/sshpass -e ssh' "$@"
  # '';

  pythonWithNumpy = pkgs.python3.withPackages (
    p: with p; [
      pandas
      numpy
      scipy
    ]
  );

  myScripts =
    let
      onChange = pkgs.writeShellScriptBin "onchange" ''
        # TODO: Add option to watch a directory other than the current directory.

        msg="usage: onchange.sh command [arg ...]
        Arguments should be what you want to run when anything on the filesystem
        changes (relative to current directory)."
        if [ -z "$1" ]; then
            printf "%s\n" "$msg"
            exit 1
        fi

        # Runs command up front because usually this is what I want.
        ( "$@" ) # || exit 1

        while true; do
            # fswatch returns exit code 0 regardless. If a file changes fswatch -1 will
            # print its name. Sets n to 1 if that happens.
            n=$(${pkgs.fswatch}/bin/fswatch -1 . | wc -l | tr -d ' \t')
            if [[ $n -gt 0 ]]; then
                ( "$@" ) # || exit 1
            else
                exit 0
            fi
        done
      '';

      less-pager = pkgs.writeShellScriptBin "less-pager" ''
        less -SXRF
      '';

      google = pkgs.writeShellScriptBin "google" ''
        ${pkgs.w3m}/bin/w3m http://www.google.com/search?q="$@"
      '';

      uncolor = pkgs.writeShellScriptBin "uncolor" ''
        while getopts ":h" opt; do
          case $opt in
              h)
                echo "Removes escaped colors from text intended for a terminal"
                echo "Usage: uncolor <file>"
                exit 0
                ;;
          esac
        done

        ${pkgs.gnused}/bin/sed 's/\x1b\[[0-9;]*[a-zA-Z]//g' "$@"
      '';
      viewhex = pkgs.writeShellScriptBin "viewhex" ''${pkgs.hexyl}/bin/hexyl "$@"'';
      viewjson = pkgs.writeShellScriptBin "viewjson" ''${pkgs.fx}/bin/fx "$@"'';
    in
    [
      onChange
      less-pager
      google
      uncolor
      viewjson
      viewhex
      (pkgs.writeShellScriptBin "ifnewer" (builtins.readFile ../../scripts/ifnewer.sh))
      (pkgs.writeShellScriptBin "wtf" (builtins.readFile ../../scripts/wtf.sh))
      (pkgs.writeShellScriptBin "frequency" (builtins.readFile ../../scripts/frequency.sh))
    ];
in
{
  imports = [
    ./cdpath.nix
    ./neovim.nix
    ./tinty.nix
    ./files.nix
    ./zed.nix
    ./fzf.nix
  ];

  nix.package = pkgs.nixVersions.stable;
  # nix.settings = {
  #   cores = 0;
  #   max-jobs = "auto";
  #   extra-experimental-features = [
  #     "flakes"
  #     "nix-command"
  #   ];
  # };

  nixpkgs.config.allowUnfree = true;
  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  #programs.dircolors = {
  #  enable = true;
  #};

  programs.direnv = {
    enable = true;
    # 2.37.1 never unloads once DIRENV_FILE is gone (direnv/direnv#1548):
    # LoadedRC() can't hash the missing file, so export returns early and
    # the old env, and direnv-why's report, stick in every directory. Drop
    # once a release includes upstream #1562 (798ef99); its tests don't
    # apply to 2.37.1, so take only the fix.
    package = pkgs.direnv.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        (pkgs.fetchpatch {
          name = "unload-deleted-envrc.patch";
          url = "https://github.com/direnv/direnv/commit/798ef99b1e003fdfc2ed6f2a969a0a7b38fb7880.patch";
          includes = [ "internal/cmd/cmd_export.go" ];
          hash = "sha256-FHx1USsvuwXByxFTdpIaUuws8gigL+KKQ3kWKpiS0lU=";
        })
      ];
    });
    nix-direnv.enable = true;
    # 3.2.0 touches the watched .rc on every load, so shells in the same
    # directory make each other reload (nix-community/nix-direnv#810). Drop
    # once a release after 3.2.0 includes upstream 94e4fe0.
    nix-direnv.package = pkgs.nix-direnv.overrideAttrs (old: {
      # src is resholve's input; patching the final stage gets overwritten.
      src = old.src.overrideAttrs (unresholved: {
        patches = (unresholved.patches or [ ]) ++ [
          (pkgs.fetchpatch {
            name = "dont-refresh-gcroots.patch";
            url = "https://github.com/nix-community/nix-direnv/commit/94e4fe0c96eb995cc29725e09cd7168b8e7fe886.patch";
            hash = "sha256-nhIKPK3Mw6y3Ef5c0M51Pm1IAyeWPm1qeA++UXUfbY4=";
          })
        ];
      });
    });
  };
  # After home-manager's `direnv hook zsh`, which has the default order.
  programs.zsh.initContent = lib.mkAfter (
    builtins.replaceStrings
      [ "@direnv@" "@jq@" ]
      [ (lib.getExe config.programs.direnv.package) (lib.getExe pkgs.jq) ]
      (builtins.readFile ../../assets/zsh/direnv-why)
  );

  programs.htop = {
    enable = true;
  };

  xdg.enable = true;

  programs.matplotlib = {
    enable = true;
  };

  programs.pandoc = {
    enable = true;
  };

  # https://github.com/nix-community/home-manager/issues/432
  programs.man.enable = false;
  home.extraOutputsToInstall = [
    "man"
    "doc"
  ];
  home.packages =
    with pkgs;
    [
      readline
      tmux
      bat
      bat-extras.batdiff
      man-pages-posix
      gitFull
      git-lfs
      gh
      ripgrep
      ripgrep-all
      graphviz
      wget
      parallel
      duc # ncdu replacement
      zip
      unzip
      p7zip
      wdiff
      fx
      jless # json viewer
      nix-prefetch-git
      nix-prefetch-github
      rusage
      merjar
      pi
      GraphEasy
      record-my-session
      bunch
      system-xcrun
      sshpass
      figlet
      toilet # ascii art
      mutt
      csvkit
      watch
      my-moreutils
      rlwrap
      # diff tools
      colordiff
      difftastic
      # The pinned diffnav hard-codes dark colours and some Nerd Font glyphs.
      # Follow tinty's terminal palette and use broadly available symbols.
      (diffnav.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ../pkgs/diffnav/tinty-ansi.patch ];
      }))
      json-diff
      # diff2html
      fd # find alternative
      hyperfine
      tree
      ack
      jq
      gron
      pigz
      xz
      ncdu
      entr
      delta
      nodejs
      duckdb
      visidata
      tinted-litecli
      mosh
      mdbook
      nmap
      rsync
      # PDF reading: text (pdftotext, mutool draw -F txt), page images
      # (pdftoppm), structure/repair (qpdf), and OCR for scanned pages.
      poppler-utils
      mupdf-headless
      qpdf
      tesseract
      pv
    ]
    ++ myScripts;
}
