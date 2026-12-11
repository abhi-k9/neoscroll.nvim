" Each Plenary spec runs in its own Neovim process. Make the checkout's
" Lua modules discoverable when started from lua/tests or the repository root.
set rtp^=../..
set rtp^=.

" Concurrent specs edit unnamed scratch buffers and can claim the same swap file.
set noswapfile
