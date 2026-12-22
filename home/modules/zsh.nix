{
  config,
  pkgs,
  lib,
  ...
}: {
  programs.zsh = {
    enable = true;
    # Prezto's directory and completion modules turn EXTENDED_GLOB on, which makes
    # `#` a glob operator: `.#devenv` matches a `.devenv` directory. Its own
    # functions and the plugins here enable it locally, and these run after Prezto.
    setOptions = ["NONOMATCH" "NO_EXTENDED_GLOB"];
    # Prezto sets LESS only when it is empty; this is its default without -S (chop long lines).
    sessionVariables.LESS = "-g -i -M -R -w -X -z-4";
    # nix-darwin's environment sets EDITOR=nano, and Prezto copies it into VISUAL.
    # hunk reads only EDITOR and, for a program named code, opens the line without
    # waiting; tools that wait for the editor to close read VISUAL first.
    sessionVariables.EDITOR = "code";
    sessionVariables.VISUAL = "vim";
    prezto = {
      enable = true;
      pmodules = [
        "git"
        "environment"
        "terminal"
        "editor"
        "history"
        "directory"
        "spectrum"
        "utility"
        "completion"
        "history-substring-search"
        "prompt"
      ];

      extraConfig = ''
        zstyle ':prezto:*:*' color 'yes'
        zstyle ':prezto:module:editor' key-bindings 'emacs'
        zstyle ':prezto:module:prompt' theme 'sorin'
      '';
    };

    # Rex exports its CLI's directory as REX_BIN_DIR. An entry in the PATH it
    # passes would be lost: nix-darwin's /etc/zshenv replaces PATH.
    profileExtra = ''
      if [[ -n ''${REX_BIN_DIR:-} ]]; then
        path+=("$REX_BIN_DIR")
      fi
    '';

    # After shellAliases (1100) so agent unaliases win over future aliases too.
    initContent = lib.mkOrder 1200 ''
      if [[ -n ''${CLAUDECODE:-} || -n ''${CURSOR_AGENT:-} ]]; then
        setopt CLOBBER
        unalias rm mv cp ln 2>/dev/null
      fi
    '';
  };
}
