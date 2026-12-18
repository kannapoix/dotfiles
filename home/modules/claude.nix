{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  cfg = config.modules.claude;

  dirNames = dir: lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir dir));
  pstackPrinciples = builtins.filter (lib.hasPrefix "principle-") (dirNames "${inputs.cursor-plugins}/pstack/skills");
  ownPrinciplesDir = ../claude/principles;
  ownPrinciples =
    if builtins.pathExists ownPrinciplesDir
    then dirNames ownPrinciplesDir
    else [];
  # builtins.split puts each match's capture groups in a list between the
  # unmatched strings.
  kommandIndexed = lib.sort lib.lessThan (lib.unique (lib.flatten (
    builtins.filter builtins.isList (builtins.split "`(principle-[a-z0-9-]+)`" (builtins.readFile ../claude/skills/kommand/SKILL.md))
  )));

  # Guarded edits of issue, PR, and comment bodies; the skills call it instead
  # of gh edit and gh api PATCH.
  ghBodyEdit = pkgs.writers.writePython3Bin "gh-body-edit" {} (builtins.readFile ../claude/bin/gh-body-edit.py);

  # Copies rather than links, so the other five weights of the static package
  # stay out of the closure.
  notoSansCjkRegularBold = pkgs.runCommand "noto-sans-cjk-regular-bold" {} ''
    mkdir -p "$out"
    cp ${pkgs.noto-fonts-cjk-sans-static}/share/fonts/opentype/noto-cjk/NotoSansCJK-{Regular,Bold}.ttc "$out"/
  '';

  # One opaque indexed PNG at the SVG's own pixel size, small enough to paste
  # into a GitHub body. White fills pixels the SVG leaves transparent. Quantizing
  # keeps at most 256 colors; dithering stays off so small text remains the
  # antialiased glyphs resvg drew.
  scopeDiagramPng = pkgs.writeShellScriptBin "scope-diagram-png" ''
    set -euo pipefail
    if [ "$#" -ne 2 ]; then
      echo "usage: scope-diagram-png input.svg output.png" >&2
      exit 2
    fi
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    ${pkgs.resvg}/bin/resvg \
      --skip-system-fonts \
      --languages ja \
      --use-fonts-dir ${notoSansCjkRegularBold} \
      --font-family 'Noto Sans CJK JP' \
      --serif-family 'Noto Sans CJK JP' \
      --sans-serif-family 'Noto Sans CJK JP' \
      --cursive-family 'Noto Sans CJK JP' \
      --fantasy-family 'Noto Sans CJK JP' \
      --monospace-family 'Noto Sans CJK JP' \
      --background '#ffffff' \
      "$1" "$tmp/rgba.png"
    ${pkgs.pngquant}/bin/pngquant \
      --nofs \
      --force \
      --output "$2" \
      256 \
      "$tmp/rgba.png"
  '';

  # The skills that also work in a claude.ai chat, with no local shell, gh, or
  # dotfiles checkout behind them.
  claudeAiSkills = ["explain-diff" "grilling" "japanese-writing" "notion-writing" "one-by-one" "review-companion"];

  claudeAiSkillsTool = pkgs.writers.writePython3Bin "claude-ai-skills" {libraries = [pkgs.python3Packages.pyyaml];} (builtins.readFile ../claude/bin/claude-ai-skills.py);

  # A .skill per entry, for the Claude desktop app to import by hand.
  claudeAiSkillBundles = pkgs.runCommand "claude-ai-skills" {} ''
    ${claudeAiSkillsTool}/bin/claude-ai-skills pack ${../claude/skills} "$out" ${lib.escapeShellArgs claudeAiSkills}
  '';

  statusLineScript = pkgs.writeShellScript "claude-statusline" ''
    input=$(cat)
    cwd=$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.workspace.current_dir // .cwd')
    model=$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.model.display_name')
    branch=$(${pkgs.git}/bin/git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
      || ${pkgs.git}/bin/git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
    short=''${cwd/#$HOME/\~}
    printf '\033[36m%s\033[0m' "$short"
    [ -n "$branch" ] && printf ' \033[32m%s\033[0m' "$branch"
    printf ' \033[35m%s\033[0m' "$model"
  '';

  baseSettings = {
    attribution.commit = "";
    statusLine = {
      type = "command";
      command = "${statusLineScript}";
    };
    # The Bash tool otherwise runs the login shell (zsh here) with its profile
    # snapshotted in, so bash scripts trip over zsh's parsing, word splitting,
    # and the path array. The override is read by the CLI and the desktop app
    # (undocumented as of 2.1.273); with no bash rc file the snapshot holds only
    # Claude Code's own defaults and the same PATH as before.
    env.CLAUDE_CODE_SHELL = "${pkgs.bashInteractive}/bin/bash";
    hooks = {
      PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                if printf '%s' "$cmd" | grep -q 'gh pr create' \
                   && ! printf '%s' "$cmd" | grep -q -- '--draft'; then
                  echo 'PRs must be created as drafts. Re-run with: gh pr create --draft' >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # One pull request per session (global CLAUDE.md).
              command = ''
                n=$(${pkgs.jq}/bin/jq -r \
                  '[.tool_input.command // "" | scan("(?:^|[^[:alnum:]_-])gh +pr +create(?![[:alnum:]_-])")] | length')
                if [ "''${n:-0}" -gt 1 ]; then
                  echo "This command opens $n pull requests. One session holds one PR, so that only its own review handling and Auto-fix write to it: open this session's PR alone, and hand each other PR to a session of its own (in the desktop app, start_session, or hand_off_to_session for the task in flight, naming the branch and what the PR is for; elsewhere, tell the user which PRs are left to open)." >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # Permission rules match only the plain spelling, so this also
              # catches `git -C dir push`, options before a rebuild subcommand,
              # and running a built generation's activate script directly. Each
              # rule adds its own reason, so a prompt names only what matched.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                has() { printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eq "$@"; }
                decide() {
                  ${pkgs.jq}/bin/jq -nc --arg d "$1" --arg r "$2" \
                    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
                }

                if has 'gh +pr +(ready|merge)'; then
                  decide deny "gh pr ready and gh pr merge are always run by the user; report that the PR is ready and stop"
                  exit 0
                fi

                reason=""
                add() { if [ -n "$reason" ]; then reason="$reason; $1"; else reason=$1; fi; }
                has '(^|[^[:alnum:]_-])git( +-[cC] +[^ ]+| +--?[[:alnum:]-]+(=[^ ]+)?)* +push([^[:alnum:]_]|$)' \
                  && add "git push: approve only if you asked for this push"
                has -e '(^|[^[:alnum:]_-])(home-manager|darwin-rebuild|nixos-rebuild)( +[^ ;&|]+)* +(switch|boot|test|activate|uninstall)([^[:alnum:]_-]|$)' -e 'run +nix-darwin' \
                  && add "config apply (home-manager, darwin-rebuild, nixos-rebuild): approve only if you asked to apply it"
                has '(result[^ /;&|]*|/nix/store/[^ /;&|]+)/activate(-user)?([^[:alnum:]_.-]|$)' \
                  && add "activate script: running a built generation's activate applies that configuration; approve only if you asked to apply it"
                if [ -n "$reason" ]; then
                  decide ask "$reason"
                fi
              '';
            }
            {
              type = "command";
              # The shell side of the Read deny on the AWS credential caches,
              # plus an SSO token handed to aws on the command line (only the
              # aws sso subcommands take --access-token). A string match, so a
              # path built up in pieces still gets through.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                if printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eq \
                     -e '\.aws/(sso|cli)/cache' \
                     -e '(^|[^[:alnum:]_-])aws [^;&|]*--access-token'; then
                  echo 'Do not read the AWS credential caches (~/.aws/sso/cache, ~/.aws/cli/cache) or pass an SSO access token to aws. To find accounts or roles, or when an SSO login is needed, ask the user to run aws configure sso or aws sso login.' >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # A glob in the first component under /nix/store, or find, ls,
              # grep and the like given the store root, walks every path nix
              # has built and does not return in time. A concrete
              # /nix/store/<hash>-<name>/... path stays allowed.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                if printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eq \
                     -e '(^|[[:space:]=])/nix/store/[^/[:space:]]*[*?]' \
                     -e '(^|[;&|(]|[[:space:]])(find|fd|ls|du|tree|rg|grep)[[:space:]]([^;&|]*[[:space:]])?/nix/store/?([[:space:];&|)]|$)'; then
                  echo 'Do not glob or search across /nix/store; it does not return in time. Ask nix for the path instead: nix eval --raw nixpkgs#<pkg>.outPath, nix build --no-link --print-out-paths <installable>, or nix path-info <installable>. A concrete /nix/store/<hash>-<name>/... path is fine.' >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # Each git push in the command is checked on its own; the git
              # push-f alias (git.nix) itself does not match.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                runs=$(printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eo \
                  '(^|[^[:alnum:]_-])git( +-[cC] +[^ ]+| +--?[[:alnum:]-]+(=[^ ]+)?)* +push([[:space:]][^;&|]*)?')
                if [ -n "$runs" ] && printf '%s\n' "$runs" \
                     | ${pkgs.gnugrep}/bin/grep -Eq ' push( .*)? (-[[:alnum:]]*f[[:alnum:]]*|--force|--force-with-lease(=[^ ]*)?|--force-if-includes|\+[^ ]+)( |$)'; then
                  echo 'Do not force-push with git push: use git push-f, which pushes the current branch with --force-with-lease --force-if-includes. Hand the user git push-f as well.' >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # In `cd dir; rest` or a cd on a line of its own, a cd that fails
              # (a scratchpad subdirectory cleared on restart, say) leaves rest
              # running in the old directory, where it writes into the
              # worktree. `cd dir || exit; rest` and `if cd dir; then` do not
              # match, and a command that turns on `set -e` passes.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                if printf '%s' "$cmd" | ${pkgs.jq}/bin/jq -Rse '
                     test("(^|[;&|(\\n])[[:blank:]]*cd([[:blank:]]+[^;&|\\n]*)?[[:blank:]]*(;|\\n[[:blank:]]*[^[:space:]])")
                     and (test("(^|[;&|\\n])[[:blank:]]*set[[:blank:]]+-[a-z]*e") | not)' >/dev/null; then
                  echo 'cd is followed by ; or a new line, so when cd fails the rest still runs in the old directory. Join it with && (with mkdir -p first when the directory may not exist), or use absolute paths.' >&2
                  exit 2
                fi
              '';
            }
            {
              type = "command";
              # A thread with a person's comment is resolved by its reviewer,
              # whatever an Auto-fix event asks. The agent's own replies go out
              # under the user's token, so the viewer's comments do not count.
              command = ''
                cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -q resolveReviewThread || exit 0
                deny() {
                  ${pkgs.jq}/bin/jq -nc --arg r "$1" \
                    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
                  exit 0
                }
                ids=$(printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eo 'PRRT_[[:alnum:]_-]+' | ${pkgs.coreutils}/bin/sort -u)
                [ -n "$ids" ] || deny "This command resolves a review thread whose id (PRRT_...) is not written in it, so who commented on it cannot be checked. Write the thread id into the command itself."
                for id in $ids; do
                  people=$(gh api graphql -f id="$id" -f query='query($id: ID!) { viewer { login } node(id: $id) { ... on PullRequestReviewThread { comments(first: 100) { nodes { author { login __typename } } } } } }' \
                    --jq '.data.viewer.login as $me | [.data.node.comments.nodes[].author | select(. == null or (.__typename != "Bot" and .login != $me)) | .login // "a deleted account"] | unique | join(", ")' 2>/dev/null) \
                    || deny "Could not read who commented on review thread $id, so it stays unresolved. Tell the user and leave it."
                  [ -z "$people" ] || deny "Review thread $id has a comment by $people. A thread with a person's comment is resolved by its reviewer, not by the agent: tell the user in one line and leave it."
                done
              '';
            }
          ];
        }
      ];
      PostToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              # Links to the PR's own commits go stale with every force push.
              # Repinning them changes no text of the description, so it runs
              # here without asking; what it cannot repin goes back to Claude.
              # It runs only once the PR's head is the local HEAD, which is
              # what a git push-f that went through leaves.
              command = ''
                input=$(cat)
                cmd=$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
                run=$(printf '%s' "$cmd" | ${pkgs.gnugrep}/bin/grep -Eo '(^|[^[:alnum:]_-])git( +-C +[^ ;&|]+)* +push-f([^[:alnum:]_-]|$)' | ${pkgs.coreutils}/bin/head -n 1)
                [ -n "$run" ] || exit 0
                dir=$(printf '%s' "$run" | ${pkgs.gnugrep}/bin/grep -Eo -- '-C +[^ ;&|]+' | ${pkgs.coreutils}/bin/tail -n 1 | ${pkgs.gnused}/bin/sed 's/^-C *//')
                cd "$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.cwd // "."')" && cd "''${dir:-.}" || exit 0
                pr=$(gh pr view --json number,state,headRefOid --jq 'select(.state == "OPEN") | "\(.number) \(.headRefOid)"' 2>/dev/null) || exit 0
                [ -n "$pr" ] || exit 0
                set -- $pr
                [ "$2" = "$(git rev-parse HEAD 2>/dev/null)" ] || exit 0
                out=$(${ghBodyEdit}/bin/gh-body-edit pr "$1" --relink-commits 2>&1)
                case "$out" in *"OK: no change"*) exit 0 ;; esac
                ${pkgs.jq}/bin/jq -nc --arg n "$1" --arg out "$out" \
                  '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: ("After git push-f, gh-body-edit pr \($n) --relink-commits ran on the PR description:\n\($out)\nOn OK, say in one line that the links were repinned. On ABORT, the links it names still point at commits the PR no longer has: tell the user which, and fix them with --replace only on their go-ahead.")}}'
              '';
            }
          ];
        }
      ];
      Stop = [
        {
          hooks = [
            {
              type = "command";
              # The reply-language line in CLAUDE.md kept failing, most often in
              # the closing text after a tool call whose output is English. When
              # the user's latest message is Japanese (3 in 10 letters or more
              # kana or kanji) and the last reply has under 1 in 10, both
              # counted without code, URLs, and tags, the reply goes back once.
              # Only messages the user typed count (origin human). A message
              # with no words of its own, such as a slash command with a URL,
              # keeps the earlier message's language, and Japanese when there
              # is none. A transcript with no typed message, as from claude -p,
              # is left alone.
              command = ''
                input=$(cat)
                [ "$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.stop_hook_active // false')" = true ] && exit 0
                transcript=$(printf '%s' "$input" | ${pkgs.jq}/bin/jq -r '.transcript_path // ""')
                [ -r "$transcript" ] || exit 0
                ${pkgs.coreutils}/bin/tail -n 2000 "$transcript" | ${pkgs.jq}/bin/jq -Rrn '
                  def text: if type == "string" then . else (map(select(.type? == "text") | .text) | join("\n")) end;
                  def prose: gsub("(?s)<system-reminder>.*?</system-reminder>|<command-[a-z]+>.*?</command-[a-z]+>|```.*?```|`[^`\n]*`|https?://[^\\s)>\\]]+"; " ");
                  def cjk: [scan("[\\p{Han}\\p{Hiragana}\\p{Katakana}]")] | length;
                  def letters: [scan("\\p{L}")] | length;
                  reduce (inputs | fromjson? | objects) as $l ({seen: false, user: null, reply: null};
                    if $l.type == "user" and $l.origin.kind? == "human" then
                      ($l.message.content | text | prose) as $t
                      | .seen = true | .reply = null
                      | if ($t | letters) > 0 then .user = $t else . end
                    elif $l.type == "assistant" then
                      ($l.message.content | if type == "array" then map(select(.type == "text") | .text) | join("\n") else "" end) as $t
                      | if ($t | length) > 0 then .reply = $t else . end
                    else . end)
                  | select(.seen and .reply != null)
                  | (.user // "日本語" | [cjk, letters]) as [$uc, $ul]
                  | (.reply | prose | [cjk, letters]) as [$rc, $rl]
                  | select($uc * 10 >= $ul * 3 and $rl >= 40 and $rc * 10 < $rl)
                  | {decision: "block", reason: "The last reply is not in Japanese, the language of the latest message from the user. Write it again in Japanese, keeping code, identifiers, commands, and quotations as they are, and call no tool for it."}'
              '';
            }
          ];
        }
      ];
    };
    permissions = {
      # Bash is not covered, and CLIs before 2.1.314 ignore the key. From
      # another project's session, `/add-dir ~/dotfiles` lets the file tools
      # edit this repo again.
      blockWritesOutsideWorkingDirectories = true;
      deny = [
        # SSO access tokens and the role credentials made from them. Bash reads
        # of the same paths go through the PreToolUse hook instead.
        "Read(~/.aws/sso/cache/**)"
        "Read(~/.aws/cli/cache/**)"
      ];
      allow = [
        "Bash(gh pr view:*)"
        "Bash(gh pr list:*)"
        "Bash(gh pr diff:*)"
        "Bash(gh pr checks:*)"
        "Bash(gh pr status:*)"
        "Bash(gh issue view:*)"
        "Bash(gh issue list:*)"
        "Bash(gh run list:*)"
        "Bash(gh run view:*)"
        "Bash(gh workflow list:*)"
        "Bash(gh workflow view:*)"
        "Bash(gh repo view:*)"
        "Bash(gh release list:*)"
        "Bash(gh release view:*)"
        "Bash(gh search:*)"
        "Bash(gh auth status)"
        "Bash(gh pr checkout:*)"
        "Bash(git fetch:*)"
        "Bash(git rebase:*)"
        "Bash(git symbolic-ref:*)"
        "Bash(git remote show:*)"
        "Bash(git rev-parse:*)"
        "Bash(git merge-base:*)"
        "Bash(git status:*)"
        # The entry skill, which verifier and kommand-agent read first, and the principle
        # bodies it sends Claude to read.
        "Read(~/.claude/skills/kommand/**)"
        "Read(~/.claude/pstack/**)"
        "Read(~/.claude/principles/**)"
      ];
    };
  };
in {
  options.modules.claude.settings = lib.mkOption {
    type = lib.types.attrs;
    default = {};
    description = "Host-specific Claude Code settings, deep-merged into the base settings.";
  };

  config = {
    home.sessionPath = ["$HOME/.local/bin"];
    # GNU coreutils and a current python3, ahead of macOS's /usr/bin in the
    # Bash tool's PATH (and the login shell's): Claude writes GNU forms such as
    # `head -c -1` and `timeout`, and /usr/bin/python3 (3.9) rejects a long
    # line holding multibyte text unless the script declares its encoding.
    home.packages = [ghBodyEdit scopeDiagramPng pkgs.coreutils pkgs.python3];
    home.file =
      {
        ".local/share/claude-ai-skills".source = claudeAiSkillBundles;
        # The whole pstack folder rather than the principle-* skills alone:
        # two principles link to sibling pstack skills, and the folder carries
        # the LICENSE. Like ~/.claude/principles, it sits outside
        # ~/.claude/skills, so none of it loads on its own.
        ".claude/pstack".source = "${inputs.cursor-plugins}/pstack";
        # The same version as a plugin, for its agents (pstack:comment-sicko,
        # pstack:poteto-agent). Claude Code loads a folder here that holds
        # .claude-plugin/plugin.json as <name>@skills-dir, unless a plugin of
        # the same name is installed from a marketplace: that one wins.
        ".claude/skills/pstack".source = "${inputs.cursor-plugins}/harness/pstack/claude-code";
      }
      // lib.listToAttrs (map (name: lib.nameValuePair ".claude/principles/${name}" {source = ownPrinciplesDir + "/${name}";}) ownPrinciples);

    # The kommand skill's indexes are written by hand, so a pstack bump that adds,
    # drops, or renames a principle, or an own principle missing from the
    # index, fails the build instead of leaving an entry that points nowhere.
    assertions = [
      {
        assertion = kommandIndexed == lib.sort lib.lessThan (pstackPrinciples ++ ownPrinciples);
        message = ''
          The principle names in backticks in home/claude/skills/kommand/SKILL.md must match the installed principles.
            indexed:   ${toString kommandIndexed}
            installed: ${toString (lib.sort lib.lessThan (pstackPrinciples ++ ownPrinciples))}
        '';
      }
    ];

    programs.claude-code = {
      enable = true;
      package = null;
      settings = lib.recursiveUpdate baseSettings cfg.settings;
      context = ../claude/CLAUDE.md;
      agentsDir = ../claude/agents;
      skills = lib.mapAttrs' (name: _: lib.nameValuePair name (../claude/skills + "/${name}")) (
        lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../claude/skills)
      );
    };
  };
}
