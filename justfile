alias t := test
alias f := format

# Run with Plenary available in your usual Neovim configuration.
test:
  nvim --headless -i NONE -c "PlenaryBustedDirectory lua/tests {minimal_init = 'lua/tests/minimal_init.vim'}"

benchmark:
  nvim --headless -i NONE -u NONE --cmd 'set rtp^=.' -l scripts/benchmark.lua

format:
  stylua lua scripts

lint:
  stylua --check lua scripts
  selene lua scripts
