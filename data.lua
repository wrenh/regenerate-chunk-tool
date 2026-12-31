local icon = "__regenerate-chunk-tool__/graphics/regenerate-chunk-tool.png"
local small_icon = "__regenerate-chunk-tool__/graphics/regenerate-chunk-tool-small.png"

data:extend({
  {
    type = "selection-tool",
    name = "regenerate-chunk-tool",
    icon = icon,
    icon_size = 64,
    flags = { "only-in-cursor", "not-stackable", "spawnable" },
    subgroup = "tool",
    order = "z[mods]-r[regenerate-chunk-tool]",
    stack_size = 1,
    hidden = true,
    select = {
      border_color = { r = 0.2, g = 0.8, b = 1 },
      cursor_box_type = "copy",
      mode = "nothing"
    },
    alt_select = {
      border_color = { r = 0.2, g = 0.8, b = 1 },
      cursor_box_type = "copy",
      mode = "nothing"
    }
  },
  {
    type = "shortcut",
    name = "regenerate-chunk-tool",
    action = "lua",
    toggleable = true,
    order = "z[mods]-r[regenerate-chunk-tool]",
    icon = icon,
    icon_size = 64,
    small_icon = small_icon,
    small_icon_size = 32
  }
})
