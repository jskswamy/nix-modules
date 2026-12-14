function godir --description "fzf-pick a directory from zoxide (or GIT_WORKSPACE) and cd or open in yazi"
    set -q GIT_WORKSPACE; or set -gx GIT_WORKSPACE "$HOME/source"

    set -l initial_prompt "zoxide> "
    set -l initial_list
    if command -q zoxide
        set initial_list (zoxide query -l 2>/dev/null)
    end
    if test (count $initial_list) -eq 0
        set initial_prompt "workspace> "
        set initial_list (fd . $GIT_WORKSPACE --exclude vendor --exclude node_modules --type d)
    end

    set -l result (
        printf '%s\n' $initial_list \
        | fzf --reverse --ansi \
            --prompt "$initial_prompt" \
            --expect=ctrl-y \
            --header '  enter: cd   ^y: yazi   ^w: workspace   ^z: zoxide' \
            --bind "ctrl-z:change-prompt(zoxide> )+reload(zoxide query -l 2>/dev/null)" \
            --bind "ctrl-w:change-prompt(workspace> )+reload(fd . \"$GIT_WORKSPACE\" --exclude vendor --exclude node_modules --type d)" \
            --preview 'eza --color always -l --git --git-ignore {} 2>/dev/null || ls -la {}'
    )

    set -l key $result[1]
    set -l dir $result[2]
    test -n "$dir"; or return 0

    if test "$key" = "ctrl-y"; and functions -q y
        y "$dir"
    else
        cd -- "$dir"
    end
end
