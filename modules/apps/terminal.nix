# The terminal, set up for every user: zsh with suggestions and colors, eza and bat in place of plain
# listings, ripgrep and fd to search, delta for diffs, lazygit, direnv for the environment of a
# project, and a greeting in the first window of a session (shell/terminal/hello.zsh).
# All of them take their colors by number from the terminal, which the theme engine fills
# (packages/theme-engine/src/terminal.rs says what each number means): 5 is the color of the
# picture on the desktop, 4 its quieter partner, 1 what is wrong, 8 what may be overlooked. So one
# set of colors is everywhere, it changes with the theme in windows that are open, and it goes along
# over SSH. NO_COLOR is respected. Whoever has an own config of one of them gets it as is.
# `, command` runs a program that is not installed, once (comma), and a command that is not there
# names the package that has it. Both look it up in an index of every command in nixpkgs, which
# is built upstream every week (flake input nix-index-database) instead of on the machine.
{
  config,
  lib,
  pkgs,
  distroFlake,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;

  # The settings of lazygit; the theme engine writes the colors beside them (lazygit.yml)
  lazygitBase = pkgs.writeText "lazygit.yml" (
    builtins.toJSON {
      disableStartupPopups = true;
      notARepository = "skip";
      promptToReturnFromSubprocess = false;
      update.method = "never";
      # Escape goes one step back and in the end leaves, as everywhere in ${branding.name}
      quitOnTopLevelReturn = true;
      gui = {
        showListFooter = false;
        showRandomTip = false;
        showCommandLog = false;
        showBottomLine = false;
      };
    }
  );

  # The desktop brings the greeting its moons and delta; a server does without them
  desktop = config.${id}.desktop.enable or false;
  moons = lib.optionalString desktop "${pkgs.callPackage ../../packages/moon { }}";

  # The colors of code (shell/terminal/code.tmTheme) beside the ones bat brings
  code = pkgs.runCommand "code-colors" { nativeBuildInputs = [ pkgs.bat ]; } ''
    mkdir -p themes $out/bat
    cp ${../../shell/terminal/code.tmTheme} themes/code.tmTheme
    HOME=$PWD BAT_CONFIG_DIR=$PWD BAT_CACHE_PATH=$out/bat bat cache --build
  '';
  # delta looks for them where bat keeps them, and only there
  delta = pkgs.symlinkJoin {
    name = "delta";
    paths = [ pkgs.delta ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = "wrapProgram $out/bin/delta --set XDG_CACHE_HOME ${code}";
  };

  # In a listing every kind has its color and its sign: folders, what can be run, the files a project
  # begins with (underlined), code, pictures; who may do what, the owner and the date step back.
  colors =
    entries: lib.concatStringsSep ":" (lib.mapAttrsToList (key: value: "${key}=${value}") entries);
  listing = {
    di = "1;35"; # folders
    ln = "34"; # links, and pipes, sockets and devices below
    pi = "34";
    so = "34";
    bd = "33";
    cd = "33";
    ex = "32"; # what can be run
    or = "31"; # a link to nothing
  };
  lsColors = colors (
    listing
    // {
      mi = "31";
      ow = "1;35";
      tw = "1;35";
      st = "1;35";
    }
  );
  ezaColors = colors (
    listing
    // lib.genAttrs [
      "ur"
      "uw"
      "gr"
      "gw"
      "gx"
      "tr"
      "tw"
      "tx"
      "uu"
      "gu"
      "da"
      "in"
      "bl"
      "hd"
      "lp"
      "xx"
      "xa"
      "gi"
      "ff"
    ] (_: "90")
    // {
      ux = "32";
      ue = "32";
      su = "33"; # runs as somebody else
      sf = "33";
      un = "33"; # belongs to somebody else
      gn = "33";
      uR = "33";
      gR = "33";
      sn = "39";
      sb = "90";
      lc = "34";
      cc = "31";
      bO = "31";
      ga = "32"; # git: new, changed, gone, moved, in conflict
      gm = "33";
      gd = "31";
      gv = "34";
      gt = "34";
      gc = "1;31";
      bu = "1;4;33"; # Cargo.toml, package.json, README and the like
      sc = "33"; # code
      im = "34"; # pictures and films
      vi = "34";
      mu = "36"; # sound
      lo = "36";
      do = "39"; # documents
      cr = "1;32"; # keys
      co = "90"; # packed
      tm = "90"; # left over by programs
      cm = "90";
    }
  );

  # fzf: a stroke beside the chosen line, no frame
  fzfOptions = [
    "--color=fg:-1,bg:-1,gutter:-1,hl:5,fg+:15,bg+:236,hl+:5:bold,query:-1,prompt:5,pointer:5,marker:4,spinner:4"
    "--color=info:8,header:8,separator:8,scrollbar:8,border:8,label:4,preview-border:8,preview-scrollbar:8"
    "--prompt='● '"
    "--pointer='│'"
    "--marker='│'"
    "--gutter=' '"
    "--scrollbar='│'"
    "--layout=reverse"
    "--height=45%"
    "--info=inline-right"
    "--no-separator"
    "--preview-window=border-left"
  ];

  # less, and man through it: bold in the color of the picture, underlined words in the second one
  # and without the line, what was found on the light, the line at the bottom quiet
  lessOptions = [
    "-R"
    "-F"
    "-i"
    "--use-color"
    "-Dd5"
    "-Du4"
    "-DS0.5"
    "-DP8"
    "-DE1"
    "-DN8"
    "-DR8"
    "-DM4"
    "-Ps?f%f  .?e%pB\\% end:?pB%pB\\%.."
  ];

  lazygit = pkgs.writeShellScriptBin "lazygit" ''
    own="''${XDG_CONFIG_HOME:-$HOME/.config}/lazygit/config.yml"
    if [ -z "''${LG_CONFIG_FILE:-}" ] && [ ! -e "$own" ]; then
      export LG_CONFIG_FILE=${lazygitBase}
      for dir in ''${XDG_RUNTIME_DIR:+"$XDG_RUNTIME_DIR/${id}/theme"} /run/${id}/theme; do
        if [ -r "$dir/lazygit.yml" ]; then
          LG_CONFIG_FILE="$LG_CONFIG_FILE,$dir/lazygit.yml"
          break
        fi
      done
    fi
    exec ${lib.getExe pkgs.lazygit} "$@"
  '';
in
{
  imports = [ distroFlake.inputs.nix-index-database.nixosModules.nix-index ];

  options.${id}.apps = {
    terminal.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "The terminal of the desktop: zsh with suggestions and the prompt of ${branding.name}, eza, bat, fzf, delta, lazygit, git, comma and fastfetch.";
    };

    git = lib.mkPackageOption pkgs "git" {
      extraDescription = "A server takes gitMinimal: no Perl, Python and manuals (about 100 MB).";
    };
  };

  config = lib.mkMerge [
    # The index of nix-index-database turns itself on, with the full database (100 MB)
    (lib.mkIf (!config.${id}.apps.terminal.enable) { programs.nix-index.enable = false; })

    (lib.mkIf config.${id}.apps.terminal.enable {
      # The small index, with only the commands, is enough for both
      programs.nix-index-database.comma.enable = true;
      programs.nix-index.package =
        distroFlake.inputs.nix-index-database.packages.${pkgs.stdenv.hostPlatform.system}.nix-index-with-small-db;

      environment.systemPackages =
        with pkgs;
        [
          eza
          bat
          ripgrep
          fd
          fzf
          (lib.hiPrio lazygit)
          pkgs.lazygit
          wget
          curl
          pciutils
          usbutils
          parted
        ]
        ++ lib.optional desktop delta;

      environment.shellAliases = {
        ls = "eza --icons=auto --group-directories-first";
        ll = "eza --icons=auto --group-directories-first --long --git";
        la = "eza --icons=auto --group-directories-first --long --git --all";
        tree = "eza --icons=auto --tree";
        cat = "bat --paging=never --style=plain";
        lg = "lazygit";
        ff = "fastfetch";
      };

      environment.variables = {
        LS_COLORS = lsColors;
        EZA_COLORS = ezaColors;
        # bat in the colors of the terminal, plain when piped
        BAT_CACHE_PATH = "${code}/bat";
        BAT_THEME = "code";
        BAT_STYLE = "numbers,changes";
        FZF_DEFAULT_OPTS = lib.concatStringsSep " " fzfOptions;
        LESS = lib.concatStringsSep " " lessOptions;
        # The bold and underlined words of a manual page as less knows them, for its colors above
        MANROFFOPT = "-c";
      };

      # git, below the user's own config: names stand out, what surrounds them steps back
      programs.git = {
        enable = true;
        package = config.${id}.apps.git;
        config = [
          {
            color = {
              status = {
                header = "brightblack";
                branch = "blue";
                localBranch = "blue";
                remoteBranch = "blue";
                nobranch = "red";
                added = "green";
                changed = "yellow";
                untracked = "normal";
                unmerged = "red bold";
              };
              branch = {
                current = "magenta bold";
                local = "normal";
                remote = "brightblack";
                upstream = "blue";
                worktree = "normal";
              };
              decorate = {
                HEAD = "magenta bold";
                branch = "blue";
                remoteBranch = "brightblack";
                tag = "yellow";
                stash = "brightblack";
              };
              diff = {
                commit = "magenta";
                meta = "brightblack";
                frag = "blue";
                func = "brightblack";
                old = "red";
                new = "green";
                whitespace = "red reverse";
              };
              grep = {
                filename = "blue";
                lineNumber = "brightblack";
                separator = "brightblack";
                match = "magenta bold";
              };
              interactive = {
                prompt = "magenta";
                header = "brightblack";
                help = "brightblack";
                error = "red";
              };
            };
          }
        ]
        ++ lib.optional desktop {
          # Diffs with their numbers, the lines on a quiet ground and the words that changed on a
          # stronger one. n and N go from file to file.
          pager = lib.genAttrs [ "diff" "show" "log" "reflog" "blame" ] (_: "delta");
          interactive.diffFilter = "delta --color-only";
          delta = {
            dark = true;
            syntax-theme = "code";
            navigate = true;
            # The ground of a line ends with its text: one that fills the row breaks into three when
            # the window gets narrower afterwards
            width = "variable";
            line-numbers = true;
            line-numbers-left-format = "{nm:>4} ";
            line-numbers-right-format = "{np:>4} │ ";
            line-numbers-left-style = "8";
            line-numbers-right-style = "8";
            line-numbers-zero-style = "8";
            line-numbers-minus-style = "1";
            line-numbers-plus-style = "2";
            minus-style = "syntax 52";
            minus-emph-style = "15 124";
            minus-empty-line-marker-style = "normal 52";
            plus-style = "syntax 22";
            plus-emph-style = "15 28";
            plus-empty-line-marker-style = "normal 22";
            whitespace-error-style = "normal 1";
            file-style = "bold 5";
            file-decoration-style = "none";
            file-added-label = "new";
            file-removed-label = "gone";
            file-renamed-label = "moved";
            file-modified-label = "";
            hunk-header-style = "8";
            hunk-header-decoration-style = "none";
            hunk-header-line-number-style = "4";
            hunk-label = "";
            commit-style = "raw";
            commit-decoration-style = "none";
            merge-conflict-begin-symbol = "│";
            merge-conflict-end-symbol = "│";
            merge-conflict-ours-diff-header-style = "bold 4";
            merge-conflict-theirs-diff-header-style = "bold 5";
            merge-conflict-ours-diff-header-decoration-style = "none";
            merge-conflict-theirs-diff-header-decoration-style = "none";
            blame-format = "{timestamp:<14} {author:<16.15} {commit:<8}";
            blame-separator-format = " {n:>4} │ ";
            blame-palette = "0 232";
            grep-file-style = "4";
            grep-line-number-style = "8";
            grep-match-word-style = "bold 5";
          };
        };
      };

      # zsh is the shell of every user: suggestions from the history while typing, commands colored
      # as they are typed, a menu on Tab (shell/terminal/look.zsh).
      users.defaultUserShell = pkgs.zsh;
      programs.zsh = {
        enable = true;
        enableCompletion = true;
        # LS_COLORS is set below, and dircolors would fill it with colors of its own
        enableLsColors = false;
        autosuggestions.enable = true;
        syntaxHighlighting.enable = true;
        histSize = 10000;
        setOptions = [
          "HIST_IGNORE_ALL_DUPS"
          "HIST_IGNORE_SPACE"
          "SHARE_HISTORY"
          "AUTO_CD"
          "INTERACTIVE_COMMENTS"
        ];
        # No questions at the first start of a user without a .zshrc
        shellInit = "zsh-newuser-install() { :; }";
        # After the plugins, which set their own again
        promptInit = lib.mkBefore ''
          if [[ -n $NO_COLOR ]]; then
            ZSH_HIGHLIGHT_HIGHLIGHTERS=() ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE=underline
          fi
        '';
        interactiveShellInit = ''
          source ${../../shell/terminal/look.zsh}
          bindkey -e
          # Up and Down look through the history for what is already typed
          autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
          zle -N up-line-or-beginning-search
          zle -N down-line-or-beginning-search
          bindkey '^[[A' up-line-or-beginning-search
          bindkey '^[[B' down-line-or-beginning-search
          bindkey '^[[1;5C' forward-word
          bindkey '^[[1;5D' backward-word
          bindkey '^[[H' beginning-of-line
          bindkey '^[[F' end-of-line
          bindkey '^[[3~' delete-char
          # The greeting, in the first window of a session. `hello` shows it again.
          MOONS=${moons}
          source ${../../shell/terminal/hello.zsh}
          alias hello='_moon_hello ${id}'
          () {
            local seen=$XDG_RUNTIME_DIR/${id}-greeted
            [[ -t 0 && -t 1 && $TERM != dumb && $SHLVL == 1 && -n $XDG_RUNTIME_DIR && ! -e $seen ]] || return
            : > $seen && _moon_hello ${id}
          }
        '';
      };

      programs.bash.enableLsColors = false;

      # Ctrl R looks through the history with fzf, Ctrl T through the files, ** Tab completes
      programs.fzf = {
        keybindings = true;
        fuzzyCompletion = true;
      };

      # The environment of a project when entering its folder (.envrc, `use flake`)
      programs.direnv = {
        enable = lib.mkDefault true;
        nix-direnv.enable = true;
        silent = true;
      };
    })
  ];
}
