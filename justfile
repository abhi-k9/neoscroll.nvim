alias t := test
alias f := format

# Run from the checkout root with Plenary loaded by your Neovim config.
# Inside Neovim, use :PlenaryBustedDirectory lua/tests {minimal_init = 'lua/tests/minimal_init.vim'}
test:
  nvim --headless -c "PlenaryBustedDirectory lua/tests {minimal_init = 'lua/tests/minimal_init.vim'}" 

# Format lua files with stylua
format:
  stylua lua/
