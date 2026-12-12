describe("health diagnostics", function()
  it("reports a user override without changing the mapping", function()
    require("neoscroll").setup({ mappings = { "zt" } })
    vim.keymap.set("n", "zt", "zz")
    local warn, advice = vim.health.warn, nil
    vim.health.warn = function(_, suggestions)
      advice = suggestions
    end
    local ok, err = pcall(require("neoscroll.health").check)
    vim.health.warn = warn
    assert.is_true(ok, err)
    assert.same({ ":verbose nmap zt" }, advice)
    assert.equals("zz", vim.fn.maparg("zt", "n"))
  end)
end)
