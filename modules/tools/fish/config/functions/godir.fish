function godir --description "fzf-pick a directory under GIT_WORKSPACE (or zoxide) and cd or open in yazi"
    set -q GIT_WORKSPACE; or set -gx GIT_WORKSPACE "$HOME/source"

    set -l result (
        fd . $GIT_WORKSPACE --exclude vendor --exclude node_modules --type d \
        | fzf --reverse --ansi \
            --expect=ctrl-y \
            --header '  enter: cd   ^y: yazi   ^z: zoxide   ^w: workspace' \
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
