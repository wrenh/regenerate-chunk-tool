local reset = require("scripts.reset")
local M = {}
M.name = "regenerate-chunk-tool-panel"
local WIDTH = 408

function M.preferences(player)
  storage.preferences = storage.preferences or {}
  local value = storage.preferences[player.index]
  if not value then
    value = { options = reset.defaults() }
    storage.preferences[player.index] = value
  end
  if value.options.confirm == nil then value.options.confirm = true end
  if value.options.refill == nil then value.options.refill = false end
  if value.options.preserve_tiles == nil then
    value.options.preserve_tiles = false
    if value.options.preserve then value.options.protect = true end
  end
  if not value.options.protect then
    value.options.preserve = false
    value.options.preserve_tiles = false
  end
  if not value.options.resources or not (value.options.preserve or value.options.preserve_tiles) then
    value.options.refill = false
  end
  return value
end

function M.close(player)
  local panel = player.gui.screen[M.name]
  if panel then
    M.preferences(player).location = panel.location
    panel.destroy()
  end
  M.preferences(player).pending = nil
end

function M.show(player)
  local preferences = M.preferences(player)
  local old = player.gui.screen[M.name]
  if old then
    preferences.location = old.location
    old.destroy()
  end
  local panel = player.gui.screen.add({ type = "frame", name = M.name, direction = "vertical" })
  panel.style.width = WIDTH
  local titlebar = panel.add({ type = "flow", name = "titlebar", direction = "horizontal", style = "frame_header_flow" })
  titlebar.add({ type = "label", name = "heading", caption = { "rct.title" }, style = "frame_title" })
  local spacer = titlebar.add({ type = "empty-widget", style = "draggable_space_header" })
  spacer.style.horizontally_stretchable = true
  spacer.style.height = 24
  titlebar.drag_target = panel
  titlebar.heading.drag_target = panel
  spacer.drag_target = panel
  titlebar.add({ type = "sprite-button", name = "tool", sprite = "item/regenerate-chunk-tool",
    style = "frame_action_button", tooltip = { "rct.tool-tooltip" } })
  titlebar.add({ type = "sprite-button", name = "close", style = "frame_action_button", sprite = "utility/close" })

  local content = panel.add({ type = "scroll-pane", name = "content", horizontal_scroll_policy = "never" })
  content.style.horizontally_stretchable = true
  content.style.maximal_height = math.max(160, math.floor(player.display_resolution.height / player.display_scale) - 160)
  for _, category in ipairs(reset.categories) do
    local checkbox = content.add({
      type = "checkbox", name = category, caption = { "rct." .. category },
      state = preferences.options[category], tags = { option = category },
      tooltip = { "rct." .. category .. "-tooltip" }
    })
    checkbox.style.horizontally_stretchable = true
  end
  content.add({ type = "checkbox", name = "protect", caption = { "rct.protect" },
    state = preferences.options.protect, tags = { option = "protect" },
    tooltip = { "rct.protect-tooltip" } })
  local preserve = content.add({ type = "checkbox", name = "preserve", caption = { "rct.preserve" },
    state = preferences.options.preserve, enabled = preferences.options.protect, visible = preferences.options.protect,
    tags = { option = "preserve" }, tooltip = { "rct.preserve-tooltip" } })
  preserve.style.left_margin = 20
  local preserve_tiles = content.add({ type = "checkbox", name = "preserve_tiles", caption = { "rct.preserve-tiles" },
    state = preferences.options.preserve_tiles, enabled = preferences.options.protect, visible = preferences.options.protect,
    tags = { option = "preserve_tiles" }, tooltip = { "rct.preserve-tiles-tooltip" } })
  preserve_tiles.style.left_margin = 20
  local preservation_enabled = preferences.options.protect
    and (preferences.options.preserve or preferences.options.preserve_tiles)
  local refill = content.add({ type = "checkbox", name = "refill", caption = { "rct.refill" },
    state = preferences.options.refill, visible = preservation_enabled,
    enabled = preservation_enabled and preferences.options.resources, tags = { option = "refill" },
    tooltip = { "rct.refill-tooltip" } })
  refill.style.left_margin = 40
  content.add({ type = "checkbox", name = "confirm_action", caption = { "rct.confirm-action" },
    state = preferences.options.confirm, tags = { option = "confirm" }, tooltip = { "rct.confirm-action-tooltip" } })
  local warning_key = preferences.options.preserve and "rct.preserve-warning"
    or preferences.options.preserve_tiles and "rct.reset-tiles-warning" or "rct.reset-warning"
  local warning = content.add({ type = "label", caption = { warning_key } })
  warning.style.single_line = false
  warning.style.maximal_width = WIDTH - 40

  local pending = preferences.pending
  if pending and preferences.options.confirm then
    local confirmation = content.add({ type = "frame", name = "confirmation", direction = "vertical" })
    confirmation.style.horizontally_stretchable = true
    local summary = confirmation.add({ type = "label", caption = { "rct.preview", #pending.chunks, pending.selected,
      pending.skipped.players, pending.skipped.structures, pending.skipped.ungenerated } })
    summary.style.single_line = false
    summary.style.maximal_width = WIDTH - 64
    local actions = confirmation.add({ type = "flow", name = "actions", direction = "horizontal" })
    actions.add({ type = "button", name = "confirm", caption = { "rct.confirm" }, style = "confirm_button",
      enabled = #pending.chunks > 0 and not storage.job })
    actions.add({ type = "button", name = "cancel", caption = { "rct.cancel" } })
  end
  local status = content.add({ type = "label", name = "status", caption = preferences.status
    or { preferences.options.confirm and "rct.select-hint" or "rct.select-immediate-hint", reset.limit } })
  status.style.single_line = false
  status.style.maximal_width = WIDTH - 48
  local reset_options = panel.add({ type = "button", name = "reset_options",
    caption = { "rct.reset-options" }, tooltip = { "rct.defaults" } })
  reset_options.style.horizontally_stretchable = true
  local location = preferences.location or { x = 16 * player.display_scale, y = 72 * player.display_scale }
  panel.location = {
    x = math.max(0, math.min(location.x, math.max(0, player.display_resolution.width - WIDTH * player.display_scale))),
    y = math.max(0, math.min(location.y, math.max(0, player.display_resolution.height - 64 * player.display_scale)))
  }
  return panel
end

function M.status(player, message)
  M.preferences(player).status = message
  local panel = player.gui.screen[M.name]
  if panel then panel.content.status.caption = message end
end

function M.context(event)
  local element = event.element
  if not element or not element.valid or element.get_mod() ~= script.mod_name then return end
  local player = game.get_player(event.player_index)
  if not player then
    log("Regenerate Chunk Tool: missing GUI player " .. tostring(event.player_index))
    return
  end
  local panel = player.gui.screen[M.name]
  if not panel then return end
  local ancestor = element
  while ancestor and ancestor ~= panel do ancestor = ancestor.parent end
  if ancestor then return player, panel end
end

return M
