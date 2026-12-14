if status --is-interactive; and command -q yazi
    # Alt+Y launches yazi and syncs the shell's cwd on exit.
    bind \ey 'y; commandline -f repaint'
end
