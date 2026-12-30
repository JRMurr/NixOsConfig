-- Rex's keys. In rextile they come after the leader, SUPER+A (./hyprland/binds.nix). Rex.app and
-- the web terminal take them without one, so typing these there runs them.
rex.bind("z", "pane.zoom")
rex.bind("f", "pane.float")
rex.bind("u", "session.undo_close")
rex.bind("/", "pane.copy_mode.enter")

-- Hyprland's own binds split right and down.
rex.bind("s>h", "pane.split", { direction = "left" })
rex.bind("s>k", "pane.split", { direction = "up" })

rex.action {
  name = "open_beside",
  title = "Open Beside",
  run = function(ctx, args)
    local _, err = rex.session.new_split{
      anchor_id = ctx.block_id,
      direction = "horizontal",
      side = "after",
      focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        options = { command = { args.program } },
      },
    }
    if err then error(err) end
  end,
}
rex.bind("g", "open_beside", { program = "lazygit" })
rex.bind("t", "open_beside", { program = "btop" })
