# Key bindings
# Edit this file directly - changes take effect immediately (just restart fish)

# Bind Ctrl+G to launch gcloud tmux selector
bind \cg gcloud_tmux

# Bind Alt+G to fuzzy-jump to a workspace/zoxide directory (Enter: cd, Ctrl+Y: yazi)
bind \eg 'godir; commandline -f repaint'
