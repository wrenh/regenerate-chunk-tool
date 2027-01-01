local reset = require("scripts.reset")
local gui = require("scripts.gui")
local TOOL = "regenerate-chunk-tool"
local advance

local function notify(player, key, ...)
  local message = { "rct." .. key, ... }
  player.print(message)
  gui.status(player, message)
  script.on_event(defines.events.on_tick, advance)
end

local function permitted(player)
  if game.is_multiplayer() and not player.admin then
    notify(player, "admin-only")
    return false
  end
  local group = player.permission_group or game.permissions.get_group(0)
  if not group.allows_action(defines.input_action.select_area) then
    notify(player, "permission-denied")
    return false
  end
  return true
end

local function take_tool(player)
  if not permitted(player) then return end
  if not player.clear_cursor() then
    notify(player, "cursor-full")
    return
  end
  if not player.cursor_stack.set_stack({ name = TOOL, count = 1 }) then
    notify(player, "tool-failed")
    return
  end
  gui.show(player)
end

local function start_plan(player, plan)
  if not permitted(player) then return end
  if not plan.surface.valid or plan.surface ~= player.surface then
    gui.preferences(player).pending = nil
    notify(player, "surface-changed")
    gui.show(player)
    return
  end
  if #plan.chunks == 0 then
    gui.preferences(player).pending = nil
    notify(player, "no-eligible-chunks", plan.skipped.players, plan.skipped.structures, plan.skipped.ungenerated)
    gui.show(player)
    return
  end
  if not reset.start(plan, player) then notify(player, "busy"); return end
  gui.preferences(player).pending = nil
  gui.show(player)
  script.on_event(defines.events.on_tick, advance)
end

advance = function()
  local job = reset.advance()
  if job then
    local player = game.get_player(job.player_index)
    local message = { job.done and "rct.completed" or "rct.progress", job.completed, job.selected or #job.chunks,
      job.skipped, job.failed, job.cliffs_restored or 0, job.cliffs_skipped or 0, job.skipped_players or 0 }
    if player then
      gui.status(player, message)
      if job.done and job.cleanup_failure then player.print({ "rct.reference-cleanup-failed", job.cleanup_failure }) end
      if job.done and (job.cliff_skipped_chunks or 0) > 0 then
        player.print({ "rct.cliff-restoration-skipped", job.cliff_skipped_chunks })
      end
      if job.done then player.print(message) end
    elseif job.done then
      log("Regenerate Chunk Tool: completed job for removed player " .. job.player_index)
    end
  end
  local pending_status = gui.expire_statuses()
  if not storage.job and not pending_status then script.on_event(defines.events.on_tick, nil) end
end

script.on_init(function() storage.preferences = {} end)
script.on_configuration_changed(function()
  storage.preferences = storage.preferences or {}
  for _, player in pairs(game.players) do
    gui.preferences(player).pending = nil
    if player.gui.screen[gui.name] then gui.show(player) end
  end
  script.on_event(defines.events.on_tick, (storage.job or gui.has_status()) and advance or nil)
end)
script.on_load(function()
  script.on_event(defines.events.on_tick, (storage.job or gui.has_status()) and advance or nil)
end)
script.on_event(defines.events.on_chunk_generated, reset.on_chunk_generated)
script.on_event(defines.events.on_entity_spawned, reset.on_entity_spawned)

script.on_event(defines.events.on_lua_shortcut, function(event)
  if event.prototype_name ~= TOOL then return end
  local player = game.get_player(event.player_index)
  if player then take_tool(player) else log("Regenerate Chunk Tool: missing shortcut player") end
end)

script.on_event(defines.events.on_player_cursor_stack_changed, function(event)
  local player = game.get_player(event.player_index)
  if not player then return end
  local holding = player.cursor_stack.valid_for_read and player.cursor_stack.name == TOOL
  player.set_shortcut_toggled(TOOL, holding)
  if holding and not player.gui.screen[gui.name] then gui.show(player) end
end)

local function selected(event)
  if event.item ~= TOOL then return end
  local player = game.get_player(event.player_index)
  if not player then
    log("Regenerate Chunk Tool: missing selection player")
    return
  end
  if not permitted(player) then return end
  if storage.job then notify(player, "busy"); return end
  if event.surface ~= player.surface then notify(player, "surface-changed"); return end
  local preferences = gui.preferences(player)
  local plan, failure = reset.prepare(event.surface, event.area, preferences.options)
  if not plan then notify(player, failure, reset.limit); return end
  preferences.status, preferences.status_expires = nil, nil
  if preferences.options.confirm then
    preferences.pending = plan
    gui.show(player)
  else
    start_plan(player, plan)
  end
end
script.on_event({ defines.events.on_player_selected_area, defines.events.on_player_alt_selected_area }, selected)

script.on_event(defines.events.on_gui_checked_state_changed, function(event)
  local player = gui.context(event)
  if not player then return end
  local option = event.element.tags.option
  local preferences = gui.preferences(player)
  if option and preferences.options[option] ~= nil then
    if (option == "protect" and preferences.options.preserve) or (option == "preserve" and preferences.options.protect) then
      gui.show(player)
      return
    end
    if option == "refill" and (not preferences.options.resources or not preferences.options.preserve) then
      gui.show(player)
      return
    end
    preferences.options[option] = event.element.state
    if option == "preserve" then
      preferences.options.preserve_tiles = event.element.state
      if event.element.state then preferences.options.protect = false end
    elseif option == "protect" and event.element.state then
      preferences.options.preserve = false
      preferences.options.preserve_tiles = false
      preferences.options.refill = false
    end
    preferences.pending = nil
    gui.show(player)
  end
end)

script.on_event(defines.events.on_gui_click, function(event)
  if event.button ~= defines.mouse_button_type.left then return end
  local player, panel = gui.context(event)
  if not player then return end
  local element = event.element
  local preferences = gui.preferences(player)
  local confirmation = panel.content.confirmation
  if element == panel.titlebar.close then
    gui.close(player)
  elseif element == panel.titlebar.tool then
    take_tool(player)
  elseif element == panel.reset_options then
    preferences.options = reset.defaults()
    preferences.pending = nil
    gui.show(player)
  elseif confirmation and element == confirmation.actions.cancel then
    preferences.pending = nil
    gui.show(player)
  elseif confirmation and element == confirmation.actions.confirm then
    local plan = preferences.pending
    if not plan then return end
    start_plan(player, plan)
  end
end)

local function surface_changed(event)
  local player = game.get_player(event.player_index)
  if player then
    gui.preferences(player).pending = nil
    if player.gui.screen[gui.name] then gui.show(player) end
  end
end
script.on_event(defines.events.on_player_changed_surface, surface_changed)
script.on_event(defines.events.on_player_controller_changed, surface_changed)
script.on_event(defines.events.on_player_display_resolution_changed, surface_changed)
script.on_event(defines.events.on_player_display_scale_changed, surface_changed)
script.on_event(defines.events.on_player_left_game, function(event)
  local player = game.get_player(event.player_index)
  if player then gui.close(player) end
end)
script.on_event(defines.events.on_player_removed, function(event)
  storage.preferences[event.player_index] = nil
end)
