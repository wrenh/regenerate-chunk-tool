local reset = require("scripts.reset")
local M = {}
M.name = "regenerate-chunk-tool-panel"
local WIDTH = 408
local STATUS_DURATION = 600

function M.preferences(player)
  storage.preferences = storage.preferences or {}
  local value = storage.preferences[player.index]
  if not value then
    value = { options = reset.defaults() }
    storage.preferences[player.index] = value
  end
  if value.options.confirm == nil then value.options.confirm = true end
  if value.options.refill == nil then value.options.refill = true end
  if value.options.preserve_creep == nil then value.options.preserve_creep = true end
  if value.options.preserve_scorch == nil then value.options.preserve_scorch = true end
  if value.options.preserve == nil then value.options.preserve = true end
  value.options.preserve = value.options.preserve or value.options.preserve_tiles or false
  value.options.preserve_tiles = value.options.preserve
  if value.options.preserve then value.options.protect = false end
  if not value.options.resources or not value.options.preserve then
    value.options.refill = false
  end
  if value.status and (not value.status_expires or game.tick >= value.status_expires) then
    value.status, value.status_expires = nil, nil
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
    style = "frame_action_button", tooltip = { "rct.tool-tooltip", reset.limit } })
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
    if category == "enemies" then
      content.add({ type = "checkbox", name = "preserve_creep", caption = { "rct.preserve-creep" },
        state = preferences.options.preserve_creep, tags = { option = "preserve_creep" },
        tooltip = { "rct.preserve-creep-tooltip" } })
    end
  end
  content.add({ type = "checkbox", name = "preserve_scorch", caption = { "rct.preserve-scorch" },
    state = preferences.options.preserve_scorch, tags = { option = "preserve_scorch" },
    tooltip = { "rct.preserve-scorch-tooltip" } })
  content.add({ type = "checkbox", name = "protect", caption = { "rct.protect" },
    state = preferences.options.protect, enabled = not preferences.options.preserve, tags = { option = "protect" },
    tooltip = { "rct.protect-tooltip" } })
  content.add({ type = "checkbox", name = "preserve", caption = { "rct.preserve" },
    state = preferences.options.preserve, enabled = not preferences.options.protect,
    tags = { option = "preserve" }, tooltip = { "rct.preserve-tooltip" } })
  local preservation_enabled = preferences.options.preserve
  local refill = content.add({ type = "checkbox", name = "refill", caption = { "rct.refill" },
    state = preferences.options.refill, visible = preservation_enabled,
    enabled = preservation_enabled and preferences.options.resources, tags = { option = "refill" },
    tooltip = { "rct.refill-tooltip" } })
  refill.style.left_margin = 20
  content.add({ type = "checkbox", name = "confirm_action", caption = { "rct.confirm-action" },
    state = preferences.options.confirm, tags = { option = "confirm" }, tooltip = { "rct.confirm-action-tooltip" } })
  local pending = preferences.pending
  if pending and preferences.options.confirm then
    local confirmation = content.add({ type = "frame", name = "confirmation", direction = "vertical" })
    confirmation.style.horizontally_stretchable = true
    local disabled_reason, hint
    if #pending.chunks == 0 then
      disabled_reason = { "rct.confirm-no-eligible", pending.skipped.players, pending.skipped.structures,
        pending.skipped.ungenerated, pending.selected }
      if pending.skipped.structures > 0 then
        hint = { "rct.confirm-structures-hint", { "rct.protect" }, { "rct.preserve" } }
      elseif pending.skipped.players > 0 then
        hint = { "rct.confirm-players-hint" }
      else
        hint = { "rct.confirm-ungenerated-hint" }
      end
    elseif storage.job then
      disabled_reason, hint = { "rct.busy" }, { "rct.confirm-busy-hint" }
    end
    local summary = confirmation.add({ type = "label", name = disabled_reason and "blocked_reason" or "summary",
      style = disabled_reason and "bold_orange_label" or "label",
      caption = disabled_reason or { "rct.preview", #pending.chunks, pending.selected,
        pending.skipped.players, pending.skipped.structures, pending.skipped.ungenerated } })
    summary.style.single_line = false
    summary.style.maximal_width = WIDTH - 64
    if hint then
      local help = confirmation.add({ type = "label", name = "blocked_hint", caption = hint })
      help.style.single_line = false
      help.style.maximal_width = WIDTH - 64
    end
    local actions = confirmation.add({ type = "flow", name = "actions", direction = "horizontal" })
    actions.add({ type = "button", name = "confirm", caption = { "rct.confirm" }, style = "confirm_button",
      enabled = not disabled_reason, tooltip = disabled_reason })
    actions.add({ type = "button", name = "cancel", caption = { "rct.cancel" } })
  end
  local status = content.add({ type = "label", name = "status", caption = preferences.status or "",
    visible = preferences.status ~= nil })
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
  local preferences = M.preferences(player)
  preferences.status, preferences.status_expires = message, message and game.tick + STATUS_DURATION or nil
  local panel = player.gui.screen[M.name]
  if panel then
    panel.content.status.caption = message or ""
    panel.content.status.visible = message ~= nil
  end
end

function M.has_status()
  for _, preferences in pairs(storage.preferences or {}) do
    if preferences.status then return true end
  end
  return false
end

function M.expire_statuses()
  local pending = false
  for index, preferences in pairs(storage.preferences or {}) do
    if preferences.status then
      if not preferences.status_expires or game.tick >= preferences.status_expires then
        preferences.status, preferences.status_expires = nil, nil
        local player = game.get_player(index)
        local panel = player and player.gui.screen[M.name]
        if panel then
          panel.content.status.caption = ""
          panel.content.status.visible = false
        end
      else
        pending = true
      end
    end
  end
  return pending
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
