function godir --description "fzf-pick a directory from zoxide + GIT_WORKSPACE repos and cd or open in yazi"
    set -q GIT_WORKSPACE; or set -gx GIT_WORKSPACE "$HOME/source"

    # Merge zoxide frecency entries with unvisited git repos under GIT_WORKSPACE
    # (matching both .git dirs and worktree .git files). Rows are "<marker>\t<path>"
    # so fuzzy matching (--nth=2), previews ({2}), and cd/yazi use the raw path.
    # Keep commands single-line so fish doesn't cartesian-expand reload(...) binds.
    set -l merge_cmd '{ if command -v zoxide >/dev/null 2>&1; then zoxide query -l 2>/dev/null | awk "NF { printf \"z\t%s\n\", \$0 }"; fi; if [ -d "$1" ] && command -v fd >/dev/null 2>&1; then fd -H --max-depth 5 --exclude vendor --exclude node_modules "^\.git$" "$1" 2>/dev/null | sed -E "s|/\.git/?$||" | sort | awk "NF { printf \"n\t%s\n\", \$0 }"; fi; } | awk -F "\t" "NF >= 2 && !seen[\$2]++ { if (\$1 == \"n\") { printf \"\033[2;33mnew\033[0m\t%s\n\", \$2 } else { printf \"   \t%s\n\", \$2 } }"'

    set -l zoxide_cmd 'zoxide query -l 2>/dev/null | awk "NF { printf \"   \t%s\n\", \$0 }"'
    set -l workspace_cmd 'fd . "$1" --exclude vendor --exclude node_modules --type d | awk "NF { printf \"   \t%s\n\", \$0 }"'

    set -l initial_prompt "dirs> "
    set -l initial_list (sh -c "$merge_cmd" _ "$GIT_WORKSPACE")

    if test (count $initial_list) -eq 0
        set initial_prompt "workspace> "
        set initial_list (fd . $GIT_WORKSPACE --exclude vendor --exclude node_modules --type d | awk 'NF { printf "   \t%s\n", $0 }')
    end

    set -l reload_all "sh -c '"(string replace -a "'" "'\\''" -- "$merge_cmd")"' _ \"$GIT_WORKSPACE\""
    set -l reload_zoxide "sh -c '"(string replace -a "'" "'\\''" -- "$zoxide_cmd")"'"
    set -l reload_workspace "sh -c '"(string replace -a "'" "'\\''" -- "$workspace_cmd")"' _ \"$GIT_WORKSPACE\""

    set -l result (
        printf '%s\n' $initial_list \
        | fzf --reverse --ansi \
            --delimiter='\t' \
            --nth=2 \
            --prompt "$initial_prompt" \
            --expect=ctrl-y \
            --header '  enter: cd   ^y: yazi   ^a: all   ^w: workspace   ^z: zoxide' \
            --bind "ctrl-a:change-prompt(dirs> )+reload($reload_all)" \
            --bind "ctrl-z:change-prompt(zoxide> )+reload($reload_zoxide)" \
            --bind "ctrl-w:change-prompt(workspace> )+reload($reload_workspace)" \
            --preview 'eza --color always -l --git --git-ignore {2} 2>/dev/null || ls -la {2}'
    )

    set -l key $result[1]
    set -l dir (string split -m 1 -f 2 -- \t "$result[2]")
    test -n "$dir"; or return 0

    if test "$key" = "ctrl-y"; and functions -q y
        y "$dir"
    else
        cd -- "$dir"
    end
end
