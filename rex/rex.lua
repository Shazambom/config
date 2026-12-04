-- Portable Rex bindings, loaded from the user's init.lua by rex/setup.sh.

-- Pi's fullscreen mode captures the mouse, so a highlight there is Pi's own and
-- Rex has no selection of its own to copy. While Pi reports itself in the block
-- (program status, OSC 7501), Cmd+C is written to Pi as the Kitty-protocol key
-- it listens for, and Pi copies its highlight. Everywhere else Cmd+C stays
-- Rex's native copy. This assumes Pi's `tuiMode` is `fullscreen`: in another
-- mode Pi ignores the key and nothing is copied.
local SUPER_C = "\27[99;9u"

rex.action{
  name = "copy_selection",
  title = "Copy",
  run = function()
    local ok, status = pcall(rex.block.call, "com.superlogical.terminal", "program_status", {})
    if ok and type(status) == "table" then
      for _, record in ipairs(status.records or {}) do
        if record.app == "pi" then
          rex.block.call("com.superlogical.terminal", "write", { data = SUPER_C })
          return "forward"
        end
      end
    end
    rex.client.queue("pane.copy")
    return "native"
  end,
}
rex.bind("cmd+c", "copy_selection")
