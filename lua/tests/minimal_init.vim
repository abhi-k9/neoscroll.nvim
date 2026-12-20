" Resolve the checkout from this file so the caller's working directory
" cannot put unrelated parent directories ahead of the plugin.
execute 'set runtimepath^=' . fnameescape(expand('<sfile>:p:h:h:h'))

" Concurrent specs edit unnamed scratch buffers and can claim the same swap file.
set noswapfile shadafile=NONE
