{pkgs, ...}: let
  defaultBranch = "$(git symbolic-ref --short refs/remotes/origin/HEAD | cut -d/ -f2-)";

  fetchTargetIfOriginBranch = ''
    if git rev-parse -q --verify "refs/remotes/origin/$target" >/dev/null || ! git rev-parse -q --verify "$target^{commit}" >/dev/null; then
      git fetch origin "$target" || exit 1
      target=origin/$target
    fi
  '';

  # Rebase onto <base> (a branch on origin, by default the PR's base, else the
  # default branch; or a commit) from the fork point in its reflog, or from the
  # old head given, which leaves out the old commits of a base that was
  # squashed or rebased.
  gitRb = pkgs.writeShellScript "git-rb" ''
    target=''${1:-$(gh pr view --json baseRefName -q .baseRefName 2>/dev/null || echo ${defaultBranch})}
    ${fetchTargetIfOriginBranch}
    if [ -n "''${2:-}" ]; then git rebase --onto "$target" "$2"
    elif [ -n "$(git rev-parse --symbolic-full-name "$target")" ]; then git rebase --fork-point "$target"
    else git rebase "$target"; fi
  '';

  # Fold fixup!, squash!, and amend! commits in without moving the base, and
  # stop if the tree changed, since that is the diff the reviewers approved.
  gitSquashFixups = pkgs.writeShellScript "git-squash-fixups" ''
    target=''${1:-${defaultBranch}}
    ${fetchTargetIfOriginBranch}
    base=$(git merge-base HEAD "$target") || exit 1
    tree=$(git rev-parse 'HEAD^{tree}')
    git rebase --autosquash --update-refs "$base" || exit 1
    [ "$(git rev-parse 'HEAD^{tree}')" = "$tree" ] || { echo "the tree changed; compare with: git diff ORIG_HEAD HEAD" >&2; exit 1; }
  '';

  gitLand = pkgs.writeShellScript "git-land" ''
    unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
    b=$(git branch --show-current)
    if [ -z "$b" ]; then echo "detached HEAD; nothing to land" >&2; exit 1; fi
    main_wt=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
    target=$(git -C "$main_wt" symbolic-ref --short -q HEAD)
    if [ "$target" != main ]; then echo "main checkout $main_wt is on '$target', expected main" >&2; exit 1; fi
    if [ "$b" = main ]; then echo "already on main; nothing to land" >&2; exit 1; fi
    if ! git merge-base --is-ancestor main "$b"; then
      echo "main has $(git rev-list --count "$b..main") commit(s) not in $b; rebase first:" >&2
      echo "  git rebase main && git land" >&2
      exit 1
    fi
    wt=$(git rev-parse --show-toplevel) || exit 1
    git -C "$main_wt" merge --ff-only "$b" || exit 1
    echo "landed $b on main"

    cd "$main_wt" || exit 1
    if ! git -C "$main_wt" worktree remove "$wt"; then
      echo "kept worktree $wt and branch $b" >&2
    elif ! git -C "$main_wt" branch -d "$b"; then
      echo "removed worktree $wt, kept branch $b" >&2
    else
      echo "removed worktree $wt"
    fi
    echo "next:"
    echo "  cd $main_wt"
    echo "  git push origin main"
  '';

  gitWtPr = pkgs.writeShellScript "git-wt-pr" ''
    num=''${1:-$(gh pr list | fzf | cut -f1)}
    [ -n "$num" ] || exit 1
    branch=$(gh pr view "$num" --json headRefName -q .headRefName) || exit 1
    main_wt=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
    held=$(git worktree list --porcelain | awk -v ref="branch refs/heads/$branch" '/^worktree /{wt=substr($0,10)} $0==ref{print wt}')
    if [ -n "$held" ]; then echo "$branch is already checked out in $held" >&2; exit 1; fi
    dir="$(dirname "$main_wt")/$(basename "$main_wt")-pr-$num-$(echo "$branch" | tr / -)"
    git worktree add --detach "$dir" && cd "$dir" && gh pr checkout "$num"
  '';
in {
  programs.git = {
    enable = true;

    ignores = [
      ".DS_Store"
      ".direnv"
      ".devenv"
      ".vscode"
      "**/.claude/settings.local.json"
    ];

    # ~/dotfiles takes session branches by fast-forward only: no merge commits, no PRs.
    includes = [
      {
        condition = "gitdir:~/dotfiles/";
        contents = {
          merge.ff = "only";
          pull.ff = "only";
        };
      }
    ];

    settings = {
      user = {
        name = "UK";
        email = "uenokan@gmail.com";
      };

      alias = {
        push-f = "push --force-with-lease --force-if-includes origin HEAD";
        list-alias = "!git config --list | perl -F\\\\. -ane 'printf \"%-20s%s\", split \"=\", join(\".\", @F[1..@F-1]), 2 if $F[0] eq \"alias\"'";
        st = "status";
        sw = "!f () { git branch | sed 's/*//g' | sed 's/ //g' | fzf; }; branch=`f`; git switch $branch";
        sw-remote = "!f () { git branch -r --list  | awk '$1 != \"origin/HEAD\" {print $1}' | cut -d/ -f2- | fzf; }; branch=`f`; git switch -c $branch origin/$branch";
        p = "add -p";
        amend-noedit = "commit --amend --no-edit";
        lg = "log --graph --pretty=tformat:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit --decorate=full";
        wt-pr = "!${gitWtPr}";
        sync = "!f () { git pull --ff-only 2>/dev/null && return; echo \"fast-forward failed (remote may have been rebased/force-pushed)\" >&2; printf \"force-sync to remote? [y/N] \" >&2; read ans; case \"$ans\" in y|Y|yes|YES) ;; *) echo \"aborted\" >&2; exit 1;; esac; if num=$(gh pr view --json number -q .number 2>/dev/null); then gh pr checkout \"$num\" --force; else git fetch && git reset --hard '@{upstream}'; fi; }; f";
        rb = "!${gitRb}";
        squash-fixups = "!${gitSquashFixups}";
        land = "!${gitLand}";
      };

      core = {
        editor = "vim";
        pager = "delta";
        # Apple's ssh rather than the nixpkgs one ahead of it on PATH: only
        # Apple's reads key passphrases from the Keychain (UseKeychain), so a
        # key works without a prompt even when the agent is empty. Nix fetches
        # git+ssh flake inputs through git as well.
        sshCommand = "/usr/bin/ssh";
      };
      interactive = {
        diffFilter = "delta --color-only --features=interactive";
      };
      delta = {
        features = "decorations";
      };
      merge = {
        tool = "vscode";
      };
      mergetool = {
        vscode = {
          cmd = "code --new-window --wait --merge $REMOTE $LOCAL $BASE $MERGED";
        };
      };
      init = {
        defaultBranch = "main";
      };
      commit = {
        verbose = true;
      };
    };
  };
}
