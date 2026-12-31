local TOOL = "regenerate-chunk-tool"
local PANEL = "regenerate-chunk-tool-panel"
local player, surface, neighbor, chest, phase, ticks, expected_tiles, neighbor_tiles, neighbor_count
local selected_chunk = { x = 4, y = 4 }
local selected_area = { left_top = { x = 128, y = 128 }, right_bottom = { x = 160, y = 160 } }
local fixtures = { "rct-test-ore", "rct-test-tree", "rct-test-rock", "rct-test-nest", "rct-test-remnant" }
local initial_counts, gleba_area, stomper, neighbor_chest, ore_position, native_area, saved_player_tiles, player_tile_positions
local drill, pumpjack, covered_ore, covered_oil, covered_amounts, saved_tile_resources
local fresh_amounts, native_refill_surface, native_refill_drill, native_refill_ore, native_refill_amount, native_refill_area
local tiled_resource_positions, tiled_resource_amounts
local vanished_resource_position
local vanished_oil_position, vanished_oil_amount, vanished_oil_initial
local expected_failures = 0
local uranium_surface, uranium_pipe, uranium_kept, uranium_missing, uranium_amounts, uranium_area

local function dispatch(name, values)
  values.name, values.player_index, values.tick = name, player.index, game.tick
  remote.call("regenerate-chunk-tests", "dispatch", values)
end

local function panel()
  return assert(player.gui.screen[PANEL], "The regeneration panel is missing")
end

local function click(element)
  dispatch(defines.events.on_gui_click, { element = element, button = defines.mouse_button_type.left })
end

local function option(name, value)
  local content = panel().content
  local element = assert(content[name == "confirm" and "confirm_action" or name])
  element.state = value
  dispatch(defines.events.on_gui_checked_state_changed, { element = element })
end

local function select(area)
  dispatch(defines.events.on_player_selected_area, { item = TOOL, surface = surface, area = area or selected_area })
end

local function confirm()
  click(panel().content.confirmation.actions.confirm)
  assert(remote.call("regenerate-chunk-tests", "job"), "Confirmation did not start a reset job")
end

local function tile_snapshot(area)
  local result = {}
  for y = area.left_top.y, area.right_bottom.y - 1 do
    for x = area.left_top.x, area.right_bottom.x - 1 do
      result[#result + 1] = surface.get_tile(x, y).name
    end
  end
  return table.concat(result, ",")
end

local function counts()
  local result = {}
  for _, name in ipairs(fixtures) do
    result[name] = surface.count_entities_filtered({ area = selected_area, name = name })
  end
  return result
end

local function neighbor_entities()
  local count = 0
  for _, entity in pairs(surface.find_entities_filtered({ area = neighbor })) do
    if entity.position.x >= neighbor.left_top.x and entity.position.x < neighbor.right_bottom.x
      and entity.position.y >= neighbor.left_top.y and entity.position.y < neighbor.right_bottom.y then
      count = count + 1
    end
  end
  return count
end

local function assert_neighbor()
  assert(tile_snapshot(neighbor) == neighbor_tiles, "Terrain in an unselected chunk was changed")
  assert(neighbor_entities() == neighbor_count, "Entities belonging to an unselected chunk were changed")
  assert(neighbor_chest.valid and neighbor_chest.get_item_count("iron-plate") == 50,
    "A player building or its inventory in an unselected chunk was changed")
end

local function tile_key(position)
  return position.x .. "," .. position.y
end

local function remember_tile(position)
  local tile = surface.get_tile(position.x, position.y)
  saved_player_tiles[#saved_player_tiles + 1] = {
    position = position, name = tile.name, hidden = tile.hidden_tile, double_hidden = tile.double_hidden_tile
  }
  player_tile_positions[tile_key(position)] = true
end

local function add_player_tiles()
  saved_player_tiles, player_tile_positions = {}, {}
  saved_tile_resources = {}
  for _, name in ipairs({ "rct-test-tree", "rct-test-ore", "rct-test-nest" }) do
    local entity = assert(surface.find_entities_filtered({ area = selected_area, name = name })[1])
    if entity.type == "resource" then
      entity.amount = 17
      saved_tile_resources[#saved_tile_resources + 1] = { name = entity.name, position = entity.position, amount = entity.amount }
    end
    local position = { x = math.floor(entity.position.x), y = math.floor(entity.position.y) }
    surface.set_tiles({ { name = name == "rct-test-tree" and "stone-path" or "concrete", position = position } },
      false, false, false)
    remember_tile(position)
  end
  local foundation = { x = 132, y = 152 }
  for _, name in ipairs({ "water", "landfill", "concrete" }) do
    surface.set_tiles({ { name = name, position = foundation } }, false, false, false)
  end
  assert(surface.get_tile(foundation.x, foundation.y).hidden_tile == "landfill",
    "The test did not create a hidden landfill layer")
  remember_tile(foundation)
  local hidden = { x = 133, y = 150 }
  surface.set_tiles({ { name = "grass-1", position = hidden } }, false, false, false)
  surface.set_hidden_tile(hidden, "landfill")
  surface.set_double_hidden_tile(hidden, "water")
  remember_tile(hidden)
  if script.active_mods["space-age"] then
    local position = { x = 134, y = 150 }
    for _, name in ipairs({ "water", "foundation", "refined-concrete" }) do
      surface.set_tiles({ { name = name, position = position } }, false, false, false)
    end
    assert(surface.get_tile(position.x, position.y).hidden_tile == "foundation",
      "The test did not create a hidden Space Age foundation")
    remember_tile(position)
  end
end

local function assert_player_tiles()
  for _, saved in ipairs(saved_player_tiles) do
    local tile = surface.get_tile(saved.position.x, saved.position.y)
    assert(tile.name == saved.name and tile.hidden_tile == saved.hidden and tile.double_hidden_tile == saved.double_hidden,
      "A player tile or hidden foundation layer changed during regeneration")
    local area = { left_top = saved.position,
      right_bottom = { x = saved.position.x + 1, y = saved.position.y + 1 } }
    for _, entity in pairs(surface.find_entities_filtered({ area = area, name = fixtures })) do
      assert(entity.type == "resource", "A regenerated natural entity overlaps a preserved player tile")
    end
  end
  for _, saved in ipairs(saved_tile_resources or {}) do
    local resource = assert(surface.find_entities_filtered({ name = saved.name, position = saved.position, radius = 0.01 })[1],
      "An existing deposit under a preserved player tile was erased")
    assert(resource.amount == saved.amount, "Ordinary tile preservation changed the remaining resource amount")
  end
  local decoratives = surface.find_decoratives_filtered({ area = selected_area })
  assert(#decoratives > 0, "Tile preservation removed decoratives from the entire chunk")
  for _, decorative in pairs(decoratives) do
    assert(not player_tile_positions[tile_key(decorative.position)],
      "Decoratives were regenerated on a preserved player tile")
  end
end

local function assert_gleba_clear()
  for _, entity in pairs(surface.find_entities_filtered({ area = gleba_area, force = "enemy" })) do
    local position = entity.position
    assert(position.x < gleba_area.left_top.x or position.x >= gleba_area.right_bottom.x
      or position.y < gleba_area.left_top.y or position.y >= gleba_area.right_bottom.y,
      "Gleba enemies remain inside the reset chunk")
  end
end

local function finish()
  log("REGENERATE_CHUNK_TESTS_PASSED")
  script.finish_test(true)
end

script.on_event(defines.events.on_tick, function()
  if not player then
    remote.call("regenerate-chunk-tests", "unit_tests")
    log("REGENERATE_CHUNK_TEST: half-open/negative boundaries, partial overlap and exact 5,120-chunk limit passed")
    player = assert(game.get_player(1))
    player.admin = true
    local settings = {
      seed = 731,
      default_enable_all_autoplace_controls = false,
      autoplace_settings = {
        entity = { treat_missing_as_default = false, settings = {} },
        decorative = { treat_missing_as_default = false, settings = { ["rct-test-decoration"] = {} } }
      }
    }
    for _, name in ipairs(fixtures) do settings.autoplace_settings.entity.settings[name] = {} end
    surface = game.create_surface("regeneration-tests", settings)
    surface.request_to_generate_chunks({ 144, 144 }, 0)
    surface.request_to_generate_chunks({ 176, 144 }, 0)
    surface.force_generate_chunk_requests()
    neighbor = { left_top = { x = 160, y = 128 }, right_bottom = { x = 192, y = 160 } }
    neighbor_chest = assert(surface.create_entity({ name = "steel-chest", position = { 176, 144 }, force = player.force }))
    neighbor_chest.insert({ name = "iron-plate", count = 50 })
    expected_tiles, neighbor_tiles = tile_snapshot(selected_area), tile_snapshot(neighbor)
    neighbor_count = neighbor_entities()
    initial_counts = counts()
    for name, count in pairs(initial_counts) do assert(count > 0, "The real generator did not create fixture " .. name) end
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 100, 100 } })
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert(player.cursor_stack.valid_for_read and player.cursor_stack.name == TOOL,
      "Toolbar shortcut did not equip the selection tool")
    assert(panel().content.enemies.state and panel().content.protect.state and panel().content.confirm_action.state
      and not panel().content.preserve_tiles.state and panel().content.preserve_tiles.enabled
      and panel().content.preserve.visible and panel().content.preserve_tiles.visible
      and not panel().content.refill.state and not panel().content.refill.visible,
      "Generation and protection defaults are incorrect")
    option("refill", true)
    assert(not panel().content.refill.state, "A hidden refill option changed the default state")
    remote.call("regenerate-chunk-tests", "legacy_preservation", player.index)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert(panel().content.preserve.state and panel().content.protect.state and panel().content.protect.enabled
      and not panel().content.preserve_tiles.state, "Upgrading old settings discarded safe entity preservation")
    click(panel().reset_options)
    assert(panel().titlebar.tool.type == "sprite-button" and panel().titlebar.tool.sprite == "item/" .. TOOL,
      "The pane tool button does not use the regeneration icon")
    assert(panel().content.children[1] == panel().content.enemies and not panel().content.generation_heading,
      "The removed surface label or generation heading is still shown")
    assert(panel().children[#panel().children] == panel().reset_options
      and panel().reset_options.caption[1] == "rct.reset-options",
      "Reset options is not the bottom button in the pane")
    assert(panel().content.protect.get_index_in_parent() < panel().content.preserve.get_index_in_parent()
      and panel().content.preserve.get_index_in_parent() < panel().content.preserve_tiles.get_index_in_parent()
      and panel().content.preserve.style.left_margin > 0
      and panel().content.preserve_tiles.style.left_margin == panel().content.preserve.style.left_margin,
      "The two preservation controls are not equally indented beneath chunk protection")
    for _, name in ipairs({ "enemies", "trees", "rocks", "cliffs", "resources", "decoratives", "other" }) do
      assert(panel().content[name].type == "checkbox" and #panel().content[name].children == 0,
        "Generation controls still contain an accordion or entity listing")
    end
    click(panel().titlebar.tool)
    assert(player.cursor_stack.name == TOOL, "The icon button did not equip the selection tool")
    local foreign = player.gui.screen.add({ type = "button", name = "foreign", tags = { category = "trees" } })
    click(foreign)
    assert(panel().content.trees.state, "A foreign GUI event changed tool options")
    foreign.destroy()
    chest = assert(surface.create_entity({ name = "steel-chest", position = { 132, 152 }, force = player.force }))
    select()
    local preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.structures == 1,
      "Full reset did not protect player structures by default")
    click(panel().content.confirmation.actions.cancel)
    assert(chest.valid and not remote.call("regenerate-chunk-tests", "job"), "Cancel destroyed a structure")
    option("preserve", true)
    option("preserve_tiles", true)
    assert(panel().content.refill.visible and panel().content.refill.enabled, "Preservation did not expose resource refill")
    option("refill", true)
    assert(panel().content.protect.enabled, "Preservation disabled the protection control")
    option("protect", false)
    assert(not panel().content.preserve.state and not panel().content.preserve_tiles.state
      and not panel().content.preserve.enabled and not panel().content.preserve_tiles.enabled
      and not panel().content.preserve.visible and not panel().content.preserve_tiles.visible
      and not panel().content.refill.visible and not panel().content.refill.state,
      "Unchecking protection did not clear, hide and disable both preservation options")
    option("preserve_tiles", true)
    option("preserve", true)
    assert(not panel().content.preserve.state and not panel().content.preserve_tiles.state,
      "A disabled preservation control changed its setting")
    option("protect", true)
    assert(panel().content.preserve.visible and panel().content.preserve_tiles.visible
      and panel().content.preserve.enabled and panel().content.preserve_tiles.enabled
      and not panel().content.preserve.state and not panel().content.preserve_tiles.state
      and not panel().content.refill.state and not panel().content.refill.visible,
      "Re-enabling protection did not show both preservation options unchecked")
    select()
    preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.structures == 1,
      "Unchecked preservation options bypassed enabled chunk protection")
    option("protect", false)
    local character = assert(surface.create_entity({ name = "character", position = { 132, 152 }, force = player.force }))
    select()
    preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.players == 1, "Override allowed a character chunk to be erased")
    option("confirm", false)
    select()
    assert(not remote.call("regenerate-chunk-tests", "job") and not panel().content.confirmation
      and panel().content.status.caption[1] == "rct.no-eligible-chunks",
      "Disabling confirmation bypassed player protection or showed a dialog")
    character.destroy()
    local restricted = assert(game.permissions.create_group("No regeneration"))
    restricted.set_allows_action(defines.input_action.select_area, false)
    restricted.add_player(player)
    select()
    assert(not remote.call("regenerate-chunk-tests", "job")
      and panel().content.status.caption[1] == "rct.permission-denied",
      "Confirmation-off mode bypassed area-selection permissions")
    game.permissions.get_group(0).add_player(player)
    if game.is_multiplayer() then
      player.admin = false
      select()
      assert(not remote.call("regenerate-chunk-tests", "job"), "A non-admin started multiplayer regeneration")
      player.admin = true
    end
    for _, name in ipairs({ "enemies", "trees", "rocks", "cliffs", "resources", "decoratives", "other" }) do
      option(name, false)
    end
    local tiles = {}
    for x = 128, 159 do
      for y = 128, 159 do tiles[#tiles + 1] = { name = "concrete", position = { x, y } } end
    end
    surface.set_tiles(tiles, false, false, false)
    select()
    assert(remote.call("regenerate-chunk-tests", "job") and not remote.call("regenerate-chunk-tests", "pending", player.index)
      and not panel().content.confirmation, "Confirmation-off mode did not start directly without a review dialog")
    phase, ticks = "filtered", game.tick
    return
  end

  assert(game.tick - ticks < 120, "Regeneration test job did not finish")
  local job = remote.call("regenerate-chunk-tests", "job")
  if job then
    if job.reference then
      assert(player.force.get_surface_hidden(game.surfaces[job.reference]), "The temporary refill surface is visible")
    end
    return
  end
  for _, candidate in pairs(game.surfaces) do
    assert(not candidate.name:find("regenerate-chunk-tool-refill-reference-", 1, true),
      "A temporary refill surface remained after completion")
  end
  assert(panel().content.status.caption[1] == "rct.completed"
    and tonumber(panel().content.status.caption[5]) == expected_failures,
    "A reset reported a failure despite appearing to finish: " .. helpers.table_to_json(panel().content.status.caption))
  if phase == "filtered" then
    assert(not chest.valid, "The explicit full-reset override did not erase a player structure")
    assert(surface.is_chunk_generated(selected_chunk), "The selected chunk was only deleted, not regenerated")
    assert(tile_snapshot(selected_area) == expected_tiles, "Terrain did not return to the generator's initial state")
    for name, count in pairs(counts()) do assert(count == 0, "An excluded category was generated: " .. name) end
    assert(surface.count_entities_filtered({ force = "enemy", type = { "unit", "spider-unit" } }) == 0,
      "Mobile enemies escaped or survived generation while Enemies was unchecked")
    assert(#surface.find_decoratives_filtered({ area = selected_area }) == 0, "Excluded decoratives remain")
    assert(player.force.is_chunk_charted(surface, selected_chunk), "The regenerated chunk was not chart-refreshed")
    assert_neighbor()
    log("REGENERATE_CHUNK_TEST: full reset restores real generated terrain, filters natural categories and refreshes the chart")
    click(panel().reset_options)
    assert(panel().content.confirm_action.state and panel().content.protect.state and not panel().content.preserve.state
      and not panel().content.preserve_tiles.state and panel().content.preserve_tiles.enabled and panel().content.preserve.enabled
      and panel().content.preserve.visible and panel().content.preserve_tiles.visible
      and not panel().content.refill.visible and not panel().content.refill.state,
      "Reset options did not restore the safety defaults")
    for _, name in ipairs({ "enemies", "trees", "rocks", "cliffs", "resources", "decoratives", "other" }) do
      assert(panel().content[name].state, "Reset options did not re-enable " .. name)
    end
    assert(not remote.call("regenerate-chunk-tests", "job"), "Reset options started an unexpected regeneration")
    select()
    assert(not remote.call("regenerate-chunk-tests", "job") and panel().content.confirmation,
      "Enabled confirmation did not wait for the explicit action")
    confirm()
    phase, ticks = "restore", game.tick
  elseif phase == "restore" then
    for name, count in pairs(counts()) do assert(count > 0, "Natural regeneration did not restore " .. name) end
    assert_neighbor()
    add_player_tiles()
    option("preserve_tiles", true)
    select()
    confirm()
    phase, ticks = "player-tiles-full", game.tick
  elseif phase == "player-tiles-full" then
    assert_player_tiles()
    assert_neighbor()
    log("REGENERATE_CHUNK_TEST: full resets keep existing ore under player tiles while excluding new natural growth and decoratives")
    click(panel().reset_options)
    assert(not panel().content.preserve_tiles.state, "Reset options did not clear tile preservation")
    select()
    confirm()
    phase, ticks = "player-tiles-off", game.tick
  elseif phase == "player-tiles-off" then
    assert(tile_snapshot(selected_area) == expected_tiles, "Turning off tile preservation did not restore natural terrain")
    for name, count in pairs(counts()) do assert(count > 0, "Turning off tile preservation did not regenerate " .. name) end
    chest = assert(surface.create_entity({ name = "steel-chest", position = { 132, 152 }, force = player.force }))
    chest.insert({ name = "iron-plate", count = 50 })
    assert(chest.get_wire_connector(defines.wire_connector_id.circuit_red, true).connect_to(
      neighbor_chest.get_wire_connector(defines.wire_connector_id.circuit_red, true), false),
      "The preservation fixture could not be wired across the chunk boundary")
    local ore = assert(surface.find_entities_filtered({ area = selected_area, name = "rct-test-ore" })[1])
    ore_position = ore.position
    ore.amount = 1
    surface.set_tiles({ { name = "concrete", position = { 132, 152 } } }, false, false, false)
    saved_player_tiles, player_tile_positions, saved_tile_resources = {}, {}, {}
    remember_tile({ x = 132, y = 152 })
    local tree = assert(surface.find_entities_filtered({ area = selected_area, name = "rct-test-tree" })[1])
    local position = { x = math.floor(tree.position.x), y = math.floor(tree.position.y) }
    surface.set_tiles({ { name = "stone-path", position = position } }, false, false, false)
    remember_tile(position)
    option("preserve", true)
    option("preserve_tiles", true)
    option("enemies", false)
    select()
    confirm()
    phase, ticks = "preserve", game.tick
  elseif phase == "preserve" then
    assert(chest.valid and chest.get_item_count("iron-plate") == 50, "Preservation rebuilt or lost the player's inventory")
    assert(chest.get_wire_connector(defines.wire_connector_id.circuit_red).connection_count == 1
      and neighbor_chest.get_wire_connector(defines.wire_connector_id.circuit_red).connection_count == 1,
      "Preservation lost wiring across the chunk boundary")
    local ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", position = ore_position, radius = 0.2 })[1])
    assert(ore.amount > 1, "Preservation mode did not regenerate a depleted resource")
    assert(surface.get_tile(132, 152).name == "concrete", "Preservation mode altered existing terrain")
    assert(surface.count_entities_filtered({ area = selected_area, force = "enemy" }) == 0,
      "Preservation did not filter enemies")
    assert_player_tiles()
    for name, count in pairs(counts()) do
      if name ~= "rct-test-nest" then assert(count > 0, "The enemy filter removed another category: " .. name) end
    end
    assert_neighbor()
    log("REGENERATE_CHUNK_TEST: combined preservation keeps entities, wiring and player tiles while excluding natural regeneration on tiles")
    chest.destroy()
    local settings = {
      seed = 731,
      default_enable_all_autoplace_controls = false,
      autoplace_settings = {
        entity = { treat_missing_as_default = false, settings = { ["rct-test-ore"] = {}, ["rct-test-oil"] = {} } },
        decorative = { treat_missing_as_default = false, settings = {} }
      }
    }
    surface = game.create_surface("covered-resource-tests", settings)
    surface.request_to_generate_chunks({ 144, 144 }, 0)
    surface.force_generate_chunk_requests()
    covered_ore = assert(surface.find_entities_filtered({
      name = "rct-test-ore", area = { { 130, 130 }, { 134, 140 } }
    })[1], "The covered-resource fixture has no ore")
    covered_oil = assert(surface.find_entities_filtered({
      name = "rct-test-oil", area = { { 146, 146 }, { 150, 150 } }
    })[1], "The covered-resource fixture has no oil")
    fresh_amounts = { ore = covered_ore.amount, oil = covered_oil.initial_amount }
    native_refill_surface = game.create_surface("native-richness-tests", game.surfaces.nauvis.map_gen_settings)
    native_refill_surface.request_to_generate_chunks({ 0, 0 }, 4)
    native_refill_surface.force_generate_chunk_requests()
    for _, resource in pairs(native_refill_surface.find_entities_filtered({ name = "iron-ore", limit = 100 })) do
      if resource.amount > 1 then native_refill_ore = resource; break end
    end
    assert(native_refill_ore, "The native refill fixture has no finite ore to deplete")
    native_refill_amount = native_refill_ore.amount
    native_refill_drill = assert(native_refill_surface.create_entity({ name = "electric-mining-drill",
      position = native_refill_ore.position, force = player.force }))
    local x, y = math.floor(native_refill_ore.position.x / 32), math.floor(native_refill_ore.position.y / 32)
    native_refill_area = { left_top = { x = x * 32, y = y * 32 }, right_bottom = { x = (x + 1) * 32, y = (y + 1) * 32 } }
    native_refill_ore.amount = 1
    drill = assert(surface.create_entity({ name = "electric-mining-drill",
      position = covered_ore.position, force = player.force }))
    pumpjack = assert(surface.create_entity({ name = "pumpjack",
      position = covered_oil.position, force = player.force }))
    covered_ore.amount, covered_oil.amount = 7, 123456
    covered_amounts = { ore = covered_ore.amount, oil = covered_oil.amount }
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 100, 100 } })
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    option("preserve_tiles", false)
    select()
    confirm()
    phase, ticks = "covered-resources", game.tick
  elseif phase == "covered-resources" then
    assert(drill.valid and pumpjack.valid, "Resource preservation rebuilt a player mining building")
    assert(covered_ore.valid and covered_ore.amount == covered_amounts.ore,
      "Enabled resources were erased or changed beneath a preserved mining drill")
    assert(covered_oil.valid and covered_oil.amount == covered_amounts.oil,
      "Enabled oil was erased or changed beneath a preserved pumpjack")
    surface.set_tiles({
      { name = "concrete", position = { x = math.floor(covered_ore.position.x), y = math.floor(covered_ore.position.y) } },
      { name = "concrete", position = { x = math.floor(covered_oil.position.x), y = math.floor(covered_oil.position.y) } }
    }, false, false, false)
    option("preserve_tiles", true)
    select()
    confirm()
    phase, ticks = "covered-resources-tiles", game.tick
  elseif phase == "covered-resources-tiles" then
    assert(drill.valid and pumpjack.valid and covered_ore.valid and covered_oil.valid,
      "Tile preservation removed a covered resource or preserved mining building")
    assert(covered_ore.amount == covered_amounts.ore and covered_oil.amount == covered_amounts.oil,
      "Tile preservation changed the remaining amounts beneath preserved buildings")
    assert(surface.get_tile(covered_ore.position).name == "concrete"
      and surface.get_tile(covered_oil.position).name == "concrete",
      "The covered-resource exception changed player tiles")
    log("REGENERATE_CHUNK_TEST: covered ore and oil keep their entities and amounts, including beneath preserved tiles")
    option("refill", true)
    select()
    confirm()
    phase, ticks = "covered-refill", game.tick
  elseif phase == "covered-refill" then
    assert(covered_ore.valid and covered_ore.amount == fresh_amounts.ore, "Finite covered ore did not return to fresh richness")
    assert(covered_oil.valid and covered_oil.amount == covered_amounts.oil,
      "Refill reduced an infinite deposit already above its initial amount")
    covered_ore.amount = 7
    covered_oil.amount = math.max(1, math.floor(fresh_amounts.oil / 2))
    select()
    confirm()
    phase, ticks = "covered-refill-depleted", game.tick
  elseif phase == "covered-refill-depleted" then
    assert(covered_ore.amount == fresh_amounts.ore and covered_oil.amount == fresh_amounts.oil,
      "Depleted finite/infinite deposits were not restored to their respective fresh/initial amounts")
    assert(drill.valid and pumpjack.valid, "Refill rebuilt or damaged preserved mining buildings")
    log("REGENERATE_CHUNK_TEST: opt-in refill restores exact finite/infinite amounts and never reduces richer deposits")
    option("resources", false)
    assert(not panel().content.refill.state and not panel().content.refill.enabled,
      "Disabling resources did not clear and disable refill")
    select()
    confirm()
    phase, ticks = "covered-resources-off", game.tick
  elseif phase == "covered-resources-off" then
    assert(drill.valid and pumpjack.valid, "Disabling resources destroyed a preserved building")
    assert(not covered_ore.valid and not covered_oil.valid
      and surface.count_entities_filtered({ area = selected_area, type = "resource" }) == 0,
      "Disabling resources retained deposits beneath preserved buildings")
    drill.destroy()
    pumpjack.destroy()
    option("resources", true)
    option("preserve", false)
    option("preserve_tiles", false)
    select()
    confirm()
    phase, ticks = "tile-only-setup", game.tick
  elseif phase == "tile-only-setup" then
    covered_ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", area = { { 130, 130 }, { 134, 140 } } })[1])
    covered_oil = assert(surface.find_entities_filtered({ name = "rct-test-oil", area = { { 146, 146 }, { 150, 150 } } })[1])
    covered_ore.amount = 23
    covered_oil.amount = math.max(1, math.floor(covered_oil.initial_amount / 2))
    tiled_resource_positions = { ore = covered_ore.position, oil = covered_oil.position }
    tiled_resource_amounts = { ore = covered_ore.amount, oil = covered_oil.amount, initial_oil = covered_oil.initial_amount }
    for _, resource in pairs(surface.find_entities_filtered({ name = "rct-test-ore", area = selected_area })) do
      if resource ~= covered_ore then
        vanished_resource_position = resource.position
        assert(resource.destroy())
        break
      end
    end
    assert(vanished_resource_position, "The vanished-deposit fixture was not created")
    for _, resource in pairs(surface.find_entities_filtered({ name = "rct-test-oil", area = selected_area })) do
      if resource ~= covered_oil then
        vanished_oil_position, vanished_oil_amount, vanished_oil_initial = resource.position, resource.amount, resource.initial_amount
        assert(resource.destroy())
        break
      end
    end
    assert(vanished_oil_position, "The vanished oil fixture was not created")
    surface.set_tiles({
      { name = "concrete", position = { x = math.floor(covered_ore.position.x), y = math.floor(covered_ore.position.y) } },
      { name = "stone-path", position = { x = math.floor(covered_oil.position.x), y = math.floor(covered_oil.position.y) } },
      { name = "concrete", position = { x = math.floor(vanished_resource_position.x), y = math.floor(vanished_resource_position.y) } },
      { name = "stone-path", position = { x = math.floor(vanished_oil_position.x), y = math.floor(vanished_oil_position.y) } }
    }, false, false, false)
    option("preserve_tiles", true)
    assert(not panel().content.preserve.state and panel().content.refill.visible and panel().content.refill.enabled
      and not panel().content.refill.state, "Tile-only preservation did not expose default-off refill")
    select()
    confirm()
    phase, ticks = "tile-only-resources", game.tick
  elseif phase == "tile-only-resources" then
    covered_ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", position = tiled_resource_positions.ore, radius = 0.01 })[1],
      "A tile-only full reset erased existing ore")
    covered_oil = assert(surface.find_entities_filtered({ name = "rct-test-oil", position = tiled_resource_positions.oil, radius = 0.01 })[1],
      "A tile-only full reset erased existing oil")
    assert(covered_ore.amount == tiled_resource_amounts.ore and covered_oil.amount == tiled_resource_amounts.oil
      and covered_oil.initial_amount == tiled_resource_amounts.initial_oil,
      "Tile-only preservation changed remaining or initial resource amounts")
    assert(surface.get_tile(tiled_resource_positions.ore).name == "concrete"
      and surface.get_tile(tiled_resource_positions.oil).name == "stone-path", "Tile-only resource retention changed paving")
    assert(#surface.find_entities_filtered({ type = "resource", position = vanished_resource_position, radius = 0.01 }) == 0,
      "Tile preservation generated a deposit that no longer existed on paving")
    assert(#surface.find_entities_filtered({ type = "resource", position = vanished_oil_position, radius = 0.01 }) == 0,
      "Ordinary preservation restored exhausted oil without opting in")
    option("refill", true)
    select()
    confirm()
    phase, ticks = "tile-only-refill", game.tick
  elseif phase == "tile-only-refill" then
    covered_ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", position = tiled_resource_positions.ore, radius = 0.01 })[1])
    covered_oil = assert(surface.find_entities_filtered({ name = "rct-test-oil", position = tiled_resource_positions.oil, radius = 0.01 })[1])
    assert(covered_ore.amount == fresh_amounts.ore and covered_oil.amount == tiled_resource_amounts.initial_oil,
      "Tile-only full-reset refill did not restore exact finite/infinite amounts")
    local exhausted = assert(surface.find_entities_filtered({
      name = "rct-test-ore", position = vanished_resource_position, radius = 0.01
    })[1], "Refill did not restore an already-vanished deposit on paving")
    assert(exhausted.amount == fresh_amounts.ore, "An exhausted deposit did not receive its fresh generator amount")
    local exhausted_oil = assert(surface.find_entities_filtered({
      name = "rct-test-oil", position = vanished_oil_position, radius = 0.01
    })[1], "Refill did not restore exhausted oil on paving")
    assert(exhausted_oil.amount == math.max(vanished_oil_amount, vanished_oil_initial)
      and exhausted_oil.initial_amount == vanished_oil_initial, "Restored exhausted oil has the wrong amounts")
    log("REGENERATE_CHUNK_TEST: tile-only ore and oil retain remaining amounts by default and refill only when requested")
    local settings = surface.map_gen_settings
    settings.property_expression_names = settings.property_expression_names or {}
    settings.property_expression_names["entity:rct-test-ore:richness"] = "rct-test-no-richness"
    surface.map_gen_settings = settings
    covered_ore.amount = 31
    select()
    confirm()
    expected_failures = 1
    phase, ticks = "refill-unavailable", game.tick
  elseif phase == "refill-unavailable" then
    covered_ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", position = tiled_resource_positions.ore, radius = 0.01 })[1])
    assert(covered_ore.amount == 31 and panel().content.status.caption[1] == "rct.completed",
      "Unavailable fresh richness erased or silently replaced a preserved deposit")
    log("REGENERATE_CHUNK_TEST: unavailable fresh richness is reported as a failure while the preserved deposit stays intact")
    option("resources", false)
    assert(not panel().content.refill.enabled and not panel().content.refill.state,
      "Resource removal did not disable tile-only refill")
    select()
    confirm()
    expected_failures = 0
    phase, ticks = "tile-only-resources-off", game.tick
  elseif phase == "tile-only-resources-off" then
    assert(surface.count_entities_filtered({ area = selected_area, type = "resource" }) == 0,
      "Resources and fluids off kept tile-only deposits")
    assert(surface.get_tile(tiled_resource_positions.ore).name == "concrete"
      and surface.get_tile(tiled_resource_positions.oil).name == "stone-path",
      "Disabling resources altered preserved paving")
    option("resources", true)
    option("preserve_tiles", false)
    assert(not panel().content.refill.visible and not panel().content.refill.state,
      "Disabling the last preservation option did not clear and hide refill")
    select()
    confirm()
    chest = assert(surface.create_entity({ name = "steel-chest", position = { 132, 152 }, force = player.force }))
    phase, ticks = "recheck", game.tick
  elseif phase == "recheck" then
    assert(chest.valid, "A newly built structure was not protected at execution time")
    log("REGENERATE_CHUNK_TEST: protection is rechecked after confirmation; unselected chunks remain untouched")
    local settings = game.surfaces.nauvis.map_gen_settings
    settings.seed = 731
    settings.autoplace_controls["enemy-base"] = { frequency = 100, size = 6, richness = 1 }
    surface = game.create_surface("native-nauvis-enemies", settings)
    surface.request_to_generate_chunks({ 3216, 3216 }, 2)
    surface.force_generate_chunk_requests()
    assert(surface.count_entities_filtered({ type = "unit-spawner", force = "enemy" }) > 0,
      "The native Nauvis generator did not create nests")
    for _, unit in pairs(surface.find_entities_filtered({ force = "enemy", type = "unit" })) do unit.destroy() end
    native_area = { left_top = { x = 98 * 32, y = 98 * 32 }, right_bottom = { x = 103 * 32, y = 103 * 32 } }
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 3000, 3000 } })
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    select(native_area)
    confirm()
    phase, ticks = "native-nauvis-reset", game.tick
  elseif phase == "native-nauvis-reset" then
    local mobile = surface.count_entities_filtered({ force = "enemy", type = "unit" })
    log("REGENERATE_CHUNK_TEST: native Nauvis mobile enemies after regeneration=" .. mobile)
    local inside_count = 0
    for _, entity in pairs(surface.find_entities_filtered({ force = "enemy", type = "unit", area = native_area })) do
      if entity.position.x >= native_area.left_top.x and entity.position.x < native_area.right_bottom.x
        and entity.position.y >= native_area.left_top.y and entity.position.y < native_area.right_bottom.y then
        inside_count = inside_count + 1
      end
    end
    local spawns = remote.call("regenerate-chunk-tests", "spawn_counts", native_area)
    log("REGENERATE_CHUNK_TEST: selected-area creatures=" .. inside_count
      .. ", surviving reset-nest creatures=" .. spawns.selected_origin .. ", neighboring-nest creatures=" .. spawns.neighbor_origin)
    assert(inside_count == 0, "Stray native Nauvis creatures survived in selected chunks")
    assert(spawns.selected_origin == 0, "Creatures spawned by reset nests survived outside the selected chunks")
    assert(spawns.neighbor_origin > 0, "The fix suppressed unrelated neighboring nests")
    for _, nest in pairs(surface.find_entities_filtered({ force = "enemy", type = "unit-spawner", area = native_area })) do
      assert(nest.position.x < native_area.left_top.x or nest.position.x >= native_area.right_bottom.x
        or nest.position.y < native_area.left_top.y or nest.position.y >= native_area.right_bottom.y,
        "Native Nauvis nests survived the unchecked Enemies option")
    end
    log("REGENERATE_CHUNK_TEST: no native Nauvis creatures from reset nests survive; neighboring nests still spawn normally")
    surface = native_refill_surface
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = native_refill_ore.position })
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    option("preserve", true)
    option("refill", true)
    select(native_refill_area)
    confirm()
    phase, ticks = "native-ore-refill", game.tick
  elseif phase == "native-ore-refill" then
    assert(native_refill_drill.valid and native_refill_ore.valid and native_refill_ore.amount == native_refill_amount,
      "Native finite ore refill did not match its actual freshly generated amount")
    log("REGENERATE_CHUNK_TEST: native finite ore refill matches its original generated richness")
    local settings = game.surfaces.nauvis.map_gen_settings
    settings.seed = 43210
    settings.autoplace_controls["uranium-ore"] = { frequency = 100, size = 6, richness = 1 }
    uranium_surface = game.create_surface("native-uranium-tests", settings)
    uranium_surface.request_to_generate_chunks({ 3216, 3216 }, 2)
    uranium_surface.force_generate_chunk_requests()
    for _, resource in pairs(uranium_surface.find_entities_filtered({ name = "uranium-ore", limit = 1000 })) do
      if resource.amount > 1 then
        local x, y = math.floor(resource.position.x / 32), math.floor(resource.position.y / 32)
        local area = { left_top = { x = x * 32, y = y * 32 },
          right_bottom = { x = (x + 1) * 32, y = (y + 1) * 32 } }
        for _, second in pairs(uranium_surface.find_entities_filtered({ name = "uranium-ore", area = area })) do
          if second ~= resource and second.amount > 1 then
            uranium_kept, uranium_missing, uranium_area = resource, second.position, area
            uranium_amounts = { kept = resource.amount, missing = second.amount }
            break
          end
        end
        if uranium_kept then break end
      end
    end
    assert(uranium_kept, "The native uranium generator did not produce two deposits in a chunk")
    uranium_pipe = assert(uranium_surface.create_entity({
      name = "pipe", position = uranium_kept.position, force = player.force
    }))
    for _, resource in pairs(uranium_surface.find_entities_filtered({ type = "resource", area = uranium_area })) do
      if resource ~= uranium_kept then resource.destroy() end
    end
    uranium_kept.amount = 1
    local tiles = {}
    for x = uranium_area.left_top.x, uranium_area.right_bottom.x - 1 do
      for y = uranium_area.left_top.y, uranium_area.right_bottom.y - 1 do
        tiles[#tiles + 1] = { name = "refined-concrete", position = { x = x, y = y } }
      end
    end
    uranium_surface.set_tiles(tiles, false, false, false)
    surface = uranium_surface
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = uranium_kept.position })
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    option("preserve_tiles", true)
    option("refill", false)
    select(uranium_area)
    confirm()
    phase, ticks = "native-uranium-preserve", game.tick
  elseif phase == "native-uranium-preserve" then
    assert(uranium_pipe.valid and uranium_kept.valid and uranium_kept.amount == 1,
      "Ordinary preservation changed uranium beneath a player pipe")
    assert(#surface.find_entities_filtered({ name = "uranium-ore", position = uranium_missing, radius = 0.01 }) == 0,
      "Ordinary preservation restored exhausted uranium without opting in")
    option("refill", true)
    select(uranium_area)
    confirm()
    phase, ticks = "native-uranium-exhausted", game.tick
  elseif phase == "native-uranium-exhausted" then
    local restored = assert(surface.find_entities_filtered({
      name = "uranium-ore", position = uranium_missing, radius = 0.01
    })[1], "Refill did not restore missing native uranium beneath paving")
    assert(restored.amount == uranium_amounts.missing and uranium_kept.amount == uranium_amounts.kept,
      "Native uranium did not return to exact fresh generator amounts")
    assert(uranium_pipe.valid and surface.get_tile(uranium_missing).name == "refined-concrete",
      "Restoring uranium destroyed a player pipe or paving")
    assert(#surface.find_decoratives_filtered({ area = uranium_area }) == 0,
      "Restoring exhausted resources regenerated decoratives on paving")
    for _, entity in pairs(surface.find_entities_filtered({ force = "neutral", area = uranium_area })) do
      if entity.position.x >= uranium_area.left_top.x and entity.position.x < uranium_area.right_bottom.x
        and entity.position.y >= uranium_area.left_top.y and entity.position.y < uranium_area.right_bottom.y then
        assert(entity.type == "resource", "Restoring uranium generated other natural entities on paving")
      end
    end
    log("REGENERATE_CHUNK_TEST: exhausted native uranium is restored beneath paving without disturbing pipes or generating decoratives")
    if script.active_mods["space-age"] then
      surface = game.planets.gleba.create_surface()
      local settings = surface.map_gen_settings
      settings.autoplace_controls.gleba_enemy_base = { frequency = 100, size = 6, richness = 1 }
      surface.map_gen_settings = settings
      local candidates = remote.call("regenerate-chunk-tests", "candidates", surface.index)
      local gleba_nest = false
      for _, name in ipairs(candidates.enemies) do
        if name == "gleba-spawner" then gleba_nest = true end
        assert(name ~= "biter-spawner", "The Gleba catalog included a Nauvis-only nest")
      end
      assert(gleba_nest, "The surface-aware catalog omitted Gleba nests")
      surface.request_to_generate_chunks({ 1200, 1200 }, 2)
      surface.force_generate_chunk_requests()
      local nest = assert(surface.find_entities_filtered({ type = "unit-spawner", force = "enemy", limit = 1 })[1],
        "The native Gleba generator did not produce a nest")
      local x, y = math.floor(nest.position.x / 32), math.floor(nest.position.y / 32)
      gleba_area = { left_top = { x = x * 32, y = y * 32 }, right_bottom = { x = (x + 1) * 32, y = (y + 1) * 32 } }
      player.set_controller({ type = defines.controllers.remote, surface = surface, position = nest.position })
      dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
      option("preserve", false)
      option("preserve_tiles", false)
      assert(panel().content.enemies, "The native Gleba options did not open")
      select(gleba_area)
      confirm()
      phase, ticks = "gleba-reset", game.tick
    else
      finish()
    end
  elseif phase == "gleba-reset" then
    assert_gleba_clear()
    stomper = assert(surface.create_entity({ name = "small-stomper-pentapod",
      position = { gleba_area.left_top.x + 16, gleba_area.left_top.y + 16 }, force = "enemy" }))
    option("preserve", true)
    select(gleba_area)
    confirm()
    phase, ticks = "gleba-preserve", game.tick
  elseif phase == "gleba-preserve" then
    assert(not stomper.valid, "Pentapods were not filtered in preservation mode")
    assert_gleba_clear()
    assert(player.force.is_chunk_charted(surface,
      { math.floor(gleba_area.left_top.x / 32), math.floor(gleba_area.left_top.y / 32) }),
      "Gleba regeneration did not refresh the player's map")
    log("REGENERATE_CHUNK_TEST: native Gleba regeneration excludes nests and pentapods in both modes")
    finish()
  end
end)
