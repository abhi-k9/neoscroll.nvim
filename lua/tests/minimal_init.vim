" Each Plenary spec runs in its own Neovim process. Make the checkout's
" Lua modules discoverable when started from lua/tests or the repository root.
set rtp^=../..
set rtp^=.
