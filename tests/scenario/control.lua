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
local cliff_area, cliff_context, cliff_reference, cliff_building, cliff_paving, cliff_terrain
local water_buildings, water_tiles, water_terrain
local water_ore = { x = 130.5, y = 134.5 }
local water_oil = { x = 147.5, y = 147.5 }
local water_supported = { x = 139.5, y = 134.5 }
local water_supported_amount
local creep_names = { "enemy-decal", "enemy-decal-transparent", "worms-decal", "shroom-decal",
  "lichen-decal", "red-croton", "red-pita", "muddy-stump" }
local creep_area = { left_top = { x = 128, y = 128 }, right_bottom = { x = 288, y = 160 } }
local creep_expected, creep_neighbor_expected, creep_building
local creep_neighbor = { left_top = { x = 288, y = 128 }, right_bottom = { x = 320, y = 160 } }
local player_skip_area = { left_top = { x = 128, y = 128 }, right_bottom = { x = 256, y = 160 } }
local player_skip_character, player_skip_ore, player_skip_tiles, player_skip_structure, player_skip_progress
local nuclear_mark, nuclear_neighbor_mark, nuclear_expected_decoratives, nuclear_neighbor_decoratives
local nuclear_tiles, nuclear_natural_tiles, nuclear_building, nuclear_paving, ordinary_scorch
local new_nuclear_mark
local operating_drill, operating_belt, operating_target, operating_harvested
local protected_rail, rail_soft_added
local feedback_first_deadline, feedback_deadline

local function dispatch(name, values)
  values.name, values.player_index, values.tick = name, player.index, game.tick
  remote.call("regenerate-chunk-tests", "dispatch", values)
end

local function panel()
  return assert(player.gui.screen[PANEL], "The regeneration panel is missing")
end

local function assert_checked_defaults()
  for _, element in ipairs(panel().content.children) do
    if element.type == "checkbox" then
      assert(element.state == (element.name ~= "protect") and element.enabled == (element.name ~= "protect") and element.visible,
        "A default option is not checked and available: " .. element.name)
    end
  end
end

local function assert_quiet_pane()
  assert(not panel().content.status.visible, "Idle panel feedback is still visible")
  for _, element in ipairs(panel().content.children) do
    if element.type == "label" then assert(not element.visible, "A permanent bottom warning or hint is still shown") end
  end
end

local function assert_skip_modes(chunks, tiles)
  local content = panel().content
  local options = remote.call("regenerate-chunk-tests", "options", player.index)
  assert(content.protect.state == chunks and content.preserve.state == tiles and options.preserve_tiles == tiles,
    "The mutually exclusive skip modes or merged tile behavior are inconsistent")
  assert(content.protect.enabled == not tiles and content.protect.visible
    and content.preserve.enabled == not chunks and content.preserve.visible
    and not content.preserve_tiles and content.protect.style.left_margin == content.preserve.style.left_margin,
    "The skip modes are nested, have incorrect enabled states or still expose the old separate tile control")
end

local function click(element)
  dispatch(defines.events.on_gui_click, { element = element, button = defines.mouse_button_type.left })
end

local function option(name, value)
  local content = panel().content
  if value and name == "protect" and content.preserve.state then
    option("preserve", false)
  elseif value and name == "preserve" and content.protect.state then
    option("protect", false)
  end
  content = panel().content
  local element = assert(content[name == "confirm" and "confirm_action" or name])
  element.state = value
  dispatch(defines.events.on_gui_checked_state_changed, { element = element })
end

local function select(area)
  dispatch(defines.events.on_player_selected_area, { item = TOOL, surface = surface, area = area or selected_area })
end

local function confirm()
  local confirmation = panel().content.confirmation
  assert(confirmation.actions.confirm.enabled and not confirmation.blocked_reason,
    "A valid selection still has disabled confirmation or a blocking reason")
  click(panel().content.confirmation.actions.confirm)
  assert(remote.call("regenerate-chunk-tests", "job"), "Confirmation did not start a reset job")
end

local function assert_blocked_confirmation(key, players, structures, ungenerated)
  local confirmation = panel().content.confirmation
  assert(not confirmation.actions.confirm.enabled and confirmation.blocked_reason
    and confirmation.blocked_reason.visible and confirmation.blocked_reason.caption[1] == key
    and confirmation.actions.confirm.tooltip[1] == key and confirmation.blocked_hint.visible,
    "Disabled confirmation does not show a visible reason, tooltip and guidance")
  if key == "rct.confirm-no-eligible" then
    local caption = confirmation.blocked_reason.caption
    assert(tonumber(caption[2]) == players and tonumber(caption[3]) == structures and tonumber(caption[4]) == ungenerated,
      "The disabled confirmation reason has incorrect skipped counts")
  end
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

local function owned_decoratives(area, names)
  local result = {}
  for _, decorative in pairs(surface.find_decoratives_filtered({ area = area, name = names })) do
    local position = decorative.position
    if position.x >= area.left_top.x and position.x < area.right_bottom.x
      and position.y >= area.left_top.y and position.y < area.right_bottom.y then
      result[#result + 1] = decorative
    end
  end
  return result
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

local function cliff_snapshot(candidate)
  local result = {}
  for _, entity in pairs(candidate.find_entities_filtered({ area = cliff_context, type = "cliff" })) do
    local position = entity.position
    if position.x >= cliff_context.left_top.x and position.x < cliff_context.right_bottom.x
      and position.y >= cliff_context.left_top.y and position.y < cliff_context.right_bottom.y then
      result[tile_key(position)] = { name = entity.name, orientation = entity.cliff_orientation }
    end
  end
  return result
end

local function assert_cliffs()
  local actual, expected = cliff_snapshot(surface), cliff_snapshot(cliff_reference)
  local count = 0
  for position, wanted in pairs(expected) do
    local entity = assert(actual[position], "A native cliff or neighboring end cap is missing")
    assert(entity.name == wanted.name and entity.orientation == wanted.orientation,
      "A cliff end cap differs at " .. position .. ": " .. entity.orientation .. " instead of " .. wanted.orientation)
    actual[position] = nil
    count = count + 1
  end
  assert(next(actual) == nil, "An unexpected or duplicate cliff was created")
  assert(cliff_building.valid and cliff_building.get_item_count("iron-plate") == 100
    and tile_snapshot(cliff_area) == cliff_terrain, "Cliff restoration changed a building, inventory or terrain")
  for _, entity in pairs(surface.find_entities_filtered({ area = cliff_context, type = "cliff" })) do
    assert(#surface.find_entities_filtered({ area = entity.bounding_box, force = player.force }) == 0,
      "A cliff collision footprint overlaps a player building")
  end
  for _, position in ipairs(cliff_paving) do
    assert(#surface.find_entities_filtered({
      area = { { position.x, position.y }, { position.x + 1, position.y + 1 } }, type = "cliff"
    }) == 0, "A cliff was restored on preserved player paving")
  end
  return count
end

local function assert_water_resources(buildings)
  assert(surface.count_entities_filtered({ area = selected_area, name = { "rct-test-ore", "rct-test-oil" } }) == 0,
    "Water-occluded resources were regenerated on player landfill")
  local supported = assert(surface.find_entities_filtered({
    name = "rct-test-seafloor-ore", position = water_supported, radius = 0.01
  })[1], "A resource legitimately generated on native water was erased")
  assert(supported.amount == water_supported_amount,
    "Native water exclusion changed an eligible deposit to " .. supported.amount .. " instead of " .. water_supported_amount)
  if buildings then
    for _, building in ipairs(water_buildings) do
      assert(building.valid and building.get_item_count("iron-plate") == 100,
        "Water resource exclusion changed a player building or its inventory")
    end
  end
  assert(tile_snapshot(selected_area) == water_terrain, "Water resource exclusion changed preserved terrain")
  for _, saved in ipairs(water_tiles) do
    local tile = surface.get_tile(saved.position)
    assert(tile.name == saved.name and tile.hidden_tile == saved.hidden and tile.double_hidden_tile == saved.double_hidden,
      "Water resource exclusion changed preserved player tile layers")
  end
end

local function add_water_resource_artifacts()
  assert(surface.create_entity({ name = "rct-test-ore", position = water_ore, amount = 17, force = "neutral" }))
  assert(surface.create_entity({ name = "rct-test-oil", position = water_oil, amount = 123456, force = "neutral" }))
end

local function start_water_resources()
  local settings = {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false,
        settings = { ["rct-test-ore"] = {}, ["rct-test-oil"] = {}, ["rct-test-seafloor-ore"] = {} } },
      tile = { treat_missing_as_default = false, settings = { ["rct-test-water"] = {} } },
      decorative = { treat_missing_as_default = false, settings = {} }
    }
  }
  surface = game.create_surface("water-occluded-resources", settings)
  surface.request_to_generate_chunks({ 144, 144 }, 0)
  surface.force_generate_chunk_requests()
  assert(surface.get_tile(water_ore).collides_with("water_tile"), "The resource fixture is not originally water")
  assert(surface.count_entities_filtered({ area = selected_area, name = { "rct-test-ore", "rct-test-oil" } }) == 0,
    "The original water did not occlude native resource placement")
  local supported = assert(surface.find_entities_filtered({
    name = "rct-test-seafloor-ore", position = water_supported, radius = 0.01
  })[1], "The native fixture did not generate an eligible seafloor deposit")
  water_supported_amount = 17
  supported.amount = water_supported_amount
  local richness = surface.calculate_tile_properties({ "entity:rct-test-ore:richness" }, { { 130, 134 } })
  assert(richness["entity:rct-test-ore:richness"][1] > 0, "The water fixture has no raw resource richness")
  water_buildings, water_tiles = {}, {}
  local tiles = {}
  for _, position in ipairs({ water_ore, water_oil, water_supported }) do
    for x = math.floor(position.x) - 2, math.floor(position.x) + 2 do
      for y = math.floor(position.y) - 2, math.floor(position.y) + 2 do
        tiles[#tiles + 1] = { name = "landfill", position = { x = x, y = y } }
      end
    end
  end
  surface.set_tiles(tiles, false, false, false)
  surface.set_tiles({ { name = "concrete", position = water_ore }, { name = "concrete", position = water_oil } },
    false, false, false)
  for _, saved in ipairs(tiles) do
    local tile = surface.get_tile(saved.position)
    water_tiles[#water_tiles + 1] = {
      position = saved.position, name = tile.name, hidden = tile.hidden_tile, double_hidden = tile.double_hidden_tile
    }
  end
  for _, position in ipairs({ water_ore, water_oil, water_supported }) do
    local building = assert(surface.create_entity({ name = "steel-chest", position = position, force = player.force }))
    building.insert({ name = "iron-plate", count = 100 })
    water_buildings[#water_buildings + 1] = building
  end
  water_terrain = tile_snapshot(selected_area)
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 144, 144 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  option("cliffs", false)
  option("preserve", true)
  option("refill", false)
  select()
  confirm()
  phase, ticks = "water-entities", game.tick
end

local function creep_snapshot(area)
  local result = {}
  for _, decorative in pairs(surface.find_decoratives_filtered({ area = area, name = creep_names })) do
    local position = decorative.position
    if position.x >= area.left_top.x and position.x < area.right_bottom.x
      and position.y >= area.left_top.y and position.y < area.right_bottom.y then
      local key = decorative.decorative.name .. ":" .. tile_key(position)
      result[key] = (result[key] or 0) + decorative.amount
    end
  end
  return result
end

local function assert_creep(expected)
  local actual = creep_snapshot(creep_area)
  for key, amount in pairs(expected) do
    assert(actual[key] == amount, "Existing creep position or amount changed: " .. key)
    actual[key] = nil
  end
  assert(next(actual) == nil, "New biter creep was generated or excluded creep remains")
  local adjacent = creep_snapshot(creep_neighbor)
  for key, amount in pairs(creep_neighbor_expected) do
    assert(adjacent[key] == amount, "Creep in an unselected neighboring chunk was changed")
    adjacent[key] = nil
  end
  assert(next(adjacent) == nil, "New creep appeared in the unselected neighboring chunk")
end

local function add_creep()
  surface.create_decoratives({ check_collision = false, decoratives = {
    { name = "enemy-decal", position = { 130, 130 }, amount = 255 },
    { name = "enemy-decal", position = { 130, 130 }, amount = 45 },
    { name = "enemy-decal-transparent", position = { 200, 140 }, amount = 2 },
    { name = "worms-decal", position = { 270, 150 }, amount = 3 },
    { name = "shroom-decal", position = { 194, 136 }, amount = 1 },
    { name = "lichen-decal", position = { 210, 136 }, amount = 2 },
    { name = "red-croton", position = { 226, 136 }, amount = 1 },
    { name = "red-pita", position = { 242, 136 }, amount = 2 },
    { name = "muddy-stump", position = { 260, 136 }, amount = 1 }
  } })
end

local function start_creep_tests()
  local settings = {
    seed = 731, default_enable_all_autoplace_controls = false,
    property_expression_names = { ["entity:rct-test-nest:probability"] = "rct-test-creep-nest-probability" },
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-nest"] = {} } },
      decorative = { treat_missing_as_default = false,
        settings = { ["rct-test-decoration"] = {}, ["enemy-decal"] = {},
          ["enemy-decal-transparent"] = {}, ["worms-decal"] = {}, ["shroom-decal"] = {},
          ["lichen-decal"] = {}, ["red-croton"] = {}, ["red-pita"] = {}, ["muddy-stump"] = {},
          ["light-mud-decal"] = {}, ["dark-mud-decal"] = {} } }
    }
  }
  surface = game.create_surface("native-creep-preservation", settings)
  surface.request_to_generate_chunks({ 208, 144 }, 3)
  surface.force_generate_chunk_requests()
  assert(next(creep_snapshot(creep_area)), "The native generator did not create the creep fixture")
  assert(next(creep_snapshot({ left_top = { x = 240, y = 128 }, right_bottom = { x = 256, y = 160 } }))
    and next(creep_snapshot({ left_top = { x = 256, y = 128 }, right_bottom = { x = 272, y = 160 } })),
    "Native nests did not create creep at the regeneration-batch boundary")
  assert(#owned_decoratives(creep_area, "rct-test-decoration") > 0,
    "The creep fixture did not generate unrelated decoratives; tile=" .. surface.get_tile(200, 140).name)
  surface.destroy_decoratives({ name = creep_names })
  add_creep()
  surface.create_decoratives({ check_collision = false,
    decoratives = { { name = "enemy-decal", position = { 288, 144 }, amount = 11 } } })
  creep_expected, creep_neighbor_expected = creep_snapshot(creep_area), creep_snapshot(creep_neighbor)
  assert(next(creep_expected), "The native creep preservation fixture is empty")
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 208, 144 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  assert(panel().content.preserve_creep.state and panel().content.preserve_creep.enabled
    and panel().content.preserve_creep.visible, "Preserve biter creep is not enabled by default")
  option("preserve", false)
  option("enemies", false)
  option("cliffs", false)
  option("resources", false)
  option("preserve_creep", false)
  select(creep_area)
  confirm()
  phase, ticks = "creep-broader-cleared", game.tick
end

local function assert_player_skip_summary(selected, skipped, players)
  local status = panel().content.status.caption
  assert(tonumber(status[3]) == selected and tonumber(status[4]) == skipped and tonumber(status[8]) == players,
    "The summary lost selected or player-skipped chunks: " .. helpers.table_to_json(status))
  assert(player_skip_character.valid and player_skip_structure.valid
    and player_skip_structure.get_item_count("iron-plate") == 50
    and player_skip_ore.valid and player_skip_ore.amount == 23
    and tile_snapshot(selected_area) == player_skip_tiles,
    "A player-protected chunk or protected structure was changed")
end

local function start_player_skip_tests()
  local settings = {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-ore"] = {} } },
      decorative = { treat_missing_as_default = false, settings = {} }
    }
  }
  surface = game.create_surface("player-skipped-summary", settings)
  for _, x in ipairs({ 144, 176, 208 }) do surface.request_to_generate_chunks({ x, 144 }, 0) end
  surface.force_generate_chunk_requests()
  assert(not surface.is_chunk_generated({ x = 7, y = 4 }), "The ungenerated summary fixture was generated")
  player_skip_ore = assert(surface.find_entities_filtered({ area = selected_area, name = "rct-test-ore" })[1])
  player_skip_ore.amount = 23
  player_skip_tiles = tile_snapshot(selected_area)
  player_skip_structure = assert(surface.create_entity({ name = "steel-chest", position = { 208, 144 }, force = player.force }))
  player_skip_structure.insert({ name = "iron-plate", count = 50 })
  player_skip_character = assert(surface.create_entity({ name = "character", position = { 132, 140 }, force = player.force }))
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 132, 140 } })
  player.set_controller({ type = defines.controllers.character, character = player_skip_character })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  option("protect", true)
  option("resources", false)
  option("cliffs", false)
  select(player_skip_area)
  local preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
  assert(preview.count == 1 and preview.skipped.players == 1 and preview.skipped.structures == 1
    and preview.skipped.ungenerated == 1, "The mixed skip preview counts are incorrect")
  confirm()
  phase, ticks = "player-skipped-preview", game.tick
end

local function nuclear_decoratives(area)
  local result = {}
  for _, decorative in ipairs(owned_decoratives(area, "nuclear-ground-patch")) do
    result[tile_key(decorative.position)] = decorative.amount
  end
  return result
end

local function assert_nuclear_decoratives(area, expected)
  local actual = nuclear_decoratives(area)
  for position, amount in pairs(expected) do
    assert(actual[position] == amount, "A nuclear ground decal changed at " .. position)
    actual[position] = nil
  end
  assert(next(actual) == nil, "New nuclear ground decals were generated")
end

local function assert_nuclear_neighbor()
  assert(nuclear_neighbor_mark.valid and not nuclear_neighbor_mark.corpse_expires
    and surface.get_tile(176, 144).name == "nuclear-ground", "Unselected nuclear residue was changed")
  assert_nuclear_decoratives(neighbor, nuclear_neighbor_decoratives)
end

local function add_nuclear_residue()
  local tiles = {}
  for _, position in ipairs(nuclear_tiles) do tiles[#tiles + 1] = { name = "nuclear-ground", position = position } end
  surface.set_tiles(tiles, false, false, false)
  nuclear_mark = assert(surface.create_entity({ name = "huge-scorchmark", position = { 136, 136 }, force = "neutral" }))
  nuclear_mark.corpse_expires = false
  surface.create_decoratives({ check_collision = false,
    decoratives = { { name = "nuclear-ground-patch", position = { 148, 148 }, amount = 7 } } })
end

local function start_nuclear_tests()
  local settings = {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-remnant"] = {} } },
      decorative = { treat_missing_as_default = false,
        settings = { ["rct-test-decoration"] = {}, ["nuclear-ground-patch"] = {} } }
    }
  }
  surface = game.create_surface("nuclear-scorch-options", settings)
  surface.request_to_generate_chunks({ 144, 144 }, 0)
  surface.request_to_generate_chunks({ 176, 144 }, 0)
  surface.force_generate_chunk_requests()
  neighbor = { left_top = { x = 160, y = 128 }, right_bottom = { x = 192, y = 160 } }
  assert(next(nuclear_decoratives(selected_area)), "The native generator did not create the nuclear decal fixture")
  surface.destroy_decoratives({ name = "nuclear-ground-patch" })
  nuclear_tiles = { { x = 132, y = 132 }, { x = 133, y = 132 }, { x = 134, y = 132 } }
  nuclear_natural_tiles = {}
  for _, position in ipairs(nuclear_tiles) do nuclear_natural_tiles[tile_key(position)] = surface.get_tile(position).name end
  add_nuclear_residue()
  surface.set_tiles({ { name = "nuclear-ground", position = { 176, 144 } } }, false, false, false)
  nuclear_neighbor_mark = assert(surface.create_entity({ name = "huge-scorchmark", position = { 176, 144 }, force = "neutral" }))
  nuclear_neighbor_mark.corpse_expires = false
  surface.create_decoratives({ check_collision = false,
    decoratives = { { name = "nuclear-ground-patch", position = { 160, 144 }, amount = 11 } } })
  nuclear_expected_decoratives, nuclear_neighbor_decoratives = nuclear_decoratives(selected_area), nuclear_decoratives(neighbor)
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 144, 144 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  assert(panel().content.preserve_scorch.state and panel().content.preserve_scorch.enabled,
    "Nuclear scorch preservation is not available by default")
  option("preserve", false)
  option("other", false)
  option("decoratives", false)
  option("resources", false)
  option("cliffs", false)
  select()
  confirm()
  phase, ticks = "nuclear-full-kept", game.tick
end

local function start_unsafe_scorch_test()
  local settings = {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-ore"] = {} } },
      tile = { treat_missing_as_default = false, settings = { ["rct-test-water"] = {} } },
      decorative = { treat_missing_as_default = false, settings = {} }
    }
  }
  surface = game.create_surface("unsafe-nuclear-ground", settings)
  surface.request_to_generate_chunks({ 144, 144 }, 0)
  surface.force_generate_chunk_requests()
  assert(surface.get_tile(132, 132).collides_with("water_tile"), "The unsafe scorch fixture was not originally water")
  surface.set_tiles({ { name = "nuclear-ground", position = { 132, 132 } } }, false, false, false)
  nuclear_building = assert(surface.create_entity({ name = "steel-chest", position = { 132.5, 132.5 }, force = player.force }))
  nuclear_building.insert({ name = "iron-plate", count = 50 })
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 144, 144 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  option("resources", false)
  option("cliffs", false)
  option("preserve_scorch", false)
  select()
  confirm()
  expected_failures = 1
  phase, ticks = "nuclear-unsafe-clear", game.tick
end

local function harvest_miner()
  operating_harvested = operating_harvested
    + operating_belt.get_transport_line(1).remove_item({ name = "iron-ore", count = 1000 })
    + operating_belt.get_transport_line(2).remove_item({ name = "iron-ore", count = 1000 })
end

local function start_mining_test()
  surface = game.create_surface("preserved-miner-connections", {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-ore"] = {} } },
      decorative = { treat_missing_as_default = false, settings = {} }
    }
  })
  surface.request_to_generate_chunks({ 144, 144 }, 0)
  surface.force_generate_chunk_requests()
  operating_target = assert(surface.find_entities_filtered({
    name = "rct-test-ore", position = { 133.5, 135.5 }, radius = 0.01
  })[1])
  operating_target.amount = 1000
  for _, resource in pairs(surface.find_entities_filtered({ area = selected_area, type = "resource" })) do
    if resource ~= operating_target then assert(resource.destroy()) end
  end
  operating_drill = assert(surface.create_entity({ name = "electric-mining-drill", position = { 135.5, 135.5 },
    direction = defines.direction.north, force = player.force }))
  local drop = operating_drill.drop_position
  operating_belt = assert(surface.create_entity({ name = "transport-belt",
    position = { x = math.floor(drop.x) + 0.5, y = math.floor(drop.y) + 0.5 },
    direction = defines.direction.north, force = player.force }))
  assert(surface.create_entity({ name = "electric-energy-interface", position = { 141, 136 }, force = player.force }))
  assert(surface.create_entity({ name = "medium-electric-pole", position = { 138.5, 135.5 }, force = player.force }))
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 144, 144 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  for _, name in ipairs({ "enemies", "trees", "rocks", "cliffs", "decoratives", "other" }) do option(name, false) end
  expected_failures, operating_harvested = 0, 0
  phase, ticks = "miner-warmup", game.tick
end

local function start_rail_test()
  surface = game.create_surface("preserved-rail-decorations", {
    seed = 731, default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = { ["rct-test-rock"] = {} } },
      decorative = { treat_missing_as_default = false,
        settings = { ["rct-test-rail-rock"] = {}, ["rct-test-rail-grass"] = {}, ["rct-test-decoration"] = {} } }
    }
  })
  surface.request_to_generate_chunks({ 144, 144 }, 0)
  surface.request_to_generate_chunks({ 112, 144 }, 0)
  surface.force_generate_chunk_requests()
  for _, rock in pairs(surface.find_entities_filtered({ area = selected_area, name = "rct-test-rock" })) do assert(rock.destroy()) end
  surface.destroy_decoratives({ name = "rct-test-rail-rock", area = selected_area })
  surface.create_decoratives({ check_collision = false, decoratives = {
    { name = "rct-test-rail-rock", position = { 144, 136 }, amount = 1 },
    { name = "rct-test-rail-rock", position = { 145, 136 }, amount = 1 },
    { name = "rct-test-rail-grass", position = { 144, 136 }, amount = 2 }
  } })
  player.set_controller({ type = defines.controllers.god })
  assert(player.teleport({ 144, 140 }, surface))
  player.force.chart(surface, selected_area)
  assert(player.cursor_stack.set_stack({ name = "rail", count = 10 }))
  player.build_from_cursor({ position = { 144, 136 }, direction = defines.direction.north })
  protected_rail = assert(surface.find_entities_filtered({ name = "straight-rail", limit = 1 })[1],
    "Native player placement did not build the rail fixture")
  assert(#surface.find_decoratives_filtered({ area = protected_rail.bounding_box, name = "rct-test-rail-rock" }) == 0,
    "Native rail placement did not remove the hard rock decoration fixture")
  assert(#surface.find_decoratives_filtered({ area = protected_rail.bounding_box, name = "rct-test-rail-grass" }) > 0,
    "Native rail placement did not retain soft grass")
  log("REGENERATE_CHUNK_TEST: native rail placement clears hard rocks and retains soft grass; policy="
    .. protected_rail.prototype.remove_decoratives .. ", building=" .. tostring(protected_rail.prototype.is_building))
  assert(player.teleport({ 112, 144 }, surface))
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  for _, name in ipairs({ "enemies", "trees", "cliffs", "resources", "other" }) do option(name, false) end
  select()
  confirm()
  phase, ticks = "rail-regenerated", game.tick
end

local function check_disabled_confirm_reasons()
  surface = game.create_surface("disabled-confirmation-reasons", { seed = 731 })
  surface.generate_with_lab_tiles = true
  surface.request_to_generate_chunks({ 176, 176 }, 1)
  surface.force_generate_chunk_requests()
  for x = 4, 6 do
    for y = 4, 6 do
      assert(surface.create_entity({ name = "steel-chest", position = { x * 32 + 16, y * 32 + 16 }, force = player.force }))
    end
  end
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 176, 176 } })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  option("protect", true)
  local area = { left_top = { x = 128, y = 128 }, right_bottom = { x = 224, y = 224 } }
  select(area)
  assert_blocked_confirmation("rct.confirm-no-eligible", 0, 9, 0)
  assert(tonumber(panel().content.confirmation.blocked_reason.caption[5]) == 9
    and panel().content.confirmation.blocked_hint.caption[1] == "rct.confirm-structures-hint",
    "The all-nine-structure case does not explain safe tile-skipping mode")
  click(panel().content.confirmation.actions.cancel)
  option("preserve", true)
  select(area)
  assert(panel().content.confirmation.actions.confirm.enabled and not panel().content.confirmation.blocked_reason,
    "Switching to tile skipping did not enable a valid selection")
  remote.call("regenerate-chunk-tests", "preview_busy", true)
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  assert_blocked_confirmation("rct.busy")
  remote.call("regenerate-chunk-tests", "preview_busy", false)
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  assert(panel().content.confirmation.actions.confirm.enabled and not panel().content.confirmation.blocked_reason,
    "The busy reason remained after the blocking job was cleared")
  click(panel().content.confirmation.actions.cancel)
  log("REGENERATE_CHUNK_TEST: disabled confirmation prominently explains all nine player-entity skips and busy jobs; valid selections remain enabled")
end

local function start_feedback_test()
  select({ left_top = { x = 0, y = 0 }, right_bottom = { x = 393248, y = 32 } })
  assert(not remote.call("regenerate-chunk-tests", "job") and panel().content.status.visible
    and panel().content.status.caption[1] == "rct.too-large", "Action feedback was not shown without an active job")
  local feedback = remote.call("regenerate-chunk-tests", "feedback", player.index)
  assert(feedback.expires == game.tick + 600 and feedback.worker, "Action feedback did not start its exact 10-second timer")
  feedback_first_deadline = feedback.expires
  phase, ticks = "feedback-timeout", game.tick
end

local function finish()
  if cliff_area then
    log("REGENERATE_CHUNK_TESTS_PASSED")
    script.finish_test(true)
    return
  end
  local settings = game.surfaces.nauvis.map_gen_settings
  settings.seed = 12345
  settings.cliff_settings.richness = 4
  settings.cliff_settings.cliff_elevation_interval = 10
  local control = settings.cliff_settings.control
  if control and control ~= "" then settings.autoplace_controls[control] = { frequency = 4, size = 1, richness = 4 } end
  settings.autoplace_settings.entity = {
    treat_missing_as_default = false, settings = { ["iron-ore"] = { frequency = 0, size = 0, richness = 0 } }
  }
  surface = game.create_surface("native-preserved-cliffs", settings)
  surface.request_to_generate_chunks({ 1008, 1008 }, 4)
  surface.force_generate_chunk_requests()
  local first = assert(surface.find_entities_filtered({ type = "cliff", area = { { 960, 960 }, { 1056, 1056 } }, limit = 1 })[1])
  local x, y = math.floor(first.position.x / 32) * 32, math.floor(first.position.y / 32) * 32
  cliff_area = { left_top = { x = x, y = y }, right_bottom = { x = x + 160, y = y + 32 } }
  cliff_context = { left_top = { x = x - 32, y = y - 32 }, right_bottom = { x = x + 192, y = y + 64 } }
  local center = { x = x + 80, y = y + 16 }
  surface.request_to_generate_chunks(center, 4)
  surface.force_generate_chunk_requests()
  cliff_reference = game.create_surface("expected-preserved-cliffs", settings)
  cliff_reference.request_to_generate_chunks(center, 4)
  cliff_reference.force_generate_chunk_requests()
  local initial = cliff_snapshot(surface)
  for position, wanted in pairs(cliff_snapshot(cliff_reference)) do
    local actual = assert(initial[position], "The native cliff reference differs before regeneration")
    assert(actual.name == wanted.name and actual.orientation == wanted.orientation,
      "The native cliff reference has different initial end caps")
  end
  local original = {}
  for _, entity in pairs(surface.find_entities_filtered({ type = "cliff", area = cliff_area })) do
    if entity.valid and entity.position.x >= x and entity.position.x < x + 160
      and entity.position.y >= y and entity.position.y < y + 32 then
      original[#original + 1] = { position = entity.position, box = entity.bounding_box }
    end
  end
  for _, entity in pairs(surface.find_entities_filtered({ type = "cliff", area = cliff_area })) do
    if entity.valid and entity.position.x >= x and entity.position.x < x + 160
      and entity.position.y >= y and entity.position.y < y + 32 then
      assert(entity.destroy({ do_cliff_correction = false }))
    end
  end
  for _, saved in ipairs(original) do
    local box = saved.box
    local position = { x = (box.left_top.x + box.right_bottom.x) / 2, y = (box.left_top.y + box.right_bottom.y) / 2 }
    if position.x < x + 28 and position.x > x + 2 and position.y > y + 3 and position.y < y + 29
      and surface.can_place_entity({ name = "steel-chest", position = position, force = player.force }) then
      cliff_building = assert(surface.create_entity({ name = "steel-chest", position = position, force = player.force }))
      break
    end
  end
  assert(cliff_building, "No building fixture in the first cliff chunk")
  cliff_building.insert({ name = "iron-plate", count = 100 })
  cliff_paving = {}
  for _, saved in ipairs(original) do
    local box = saved.box
    local position = { x = math.floor((box.left_top.x + box.right_bottom.x) / 2),
      y = math.floor((box.left_top.y + box.right_bottom.y) / 2) }
    if position.x > x + 130 and position.x < x + 156 and position.y > y + 3 and position.y < y + 28 then
      cliff_paving[1] = position
      surface.set_tiles({ { name = "concrete", position = position } }, false, false, false)
      break
    end
  end
  assert(#cliff_paving > 0, "No paving fixture in the second cliff batch")
  local current = cliff_snapshot(surface)
  for _, entity in pairs(cliff_reference.find_entities_filtered({ area = cliff_context, type = "cliff" })) do
    if entity.valid then
      local position = entity.position
      if position.x >= cliff_context.left_top.x and position.x < cliff_context.right_bottom.x
        and position.y >= cliff_context.left_top.y and position.y < cliff_context.right_bottom.y
        and (position.x < x or position.x >= x + 160 or position.y < y or position.y >= y + 32)
        and not current[tile_key(position)] then assert(entity.destroy({ do_cliff_correction = true })) end
    end
  end
  while true do
    local removed = 0
    for _, entity in pairs(cliff_reference.find_entities_filtered({ area = cliff_area, type = "cliff" })) do
      if entity.valid and entity.position.x >= x and entity.position.x < x + 160
        and entity.position.y >= y and entity.position.y < y + 32 then
        local blocked = #surface.find_entities_filtered({ area = entity.bounding_box, force = player.force }) > 0
        for _, position in ipairs(cliff_paving) do
          for _, candidate in pairs(cliff_reference.find_entities_filtered({
            area = { { position.x, position.y }, { position.x + 1, position.y + 1 } }, type = "cliff"
          })) do
            if candidate == entity then blocked = true end
          end
        end
        if blocked then assert(entity.destroy({ do_cliff_correction = true })); removed = removed + 1 end
      end
    end
    if removed == 0 then break end
  end
  cliff_terrain = tile_snapshot(cliff_area)
  player.set_controller({ type = defines.controllers.remote, surface = surface, position = center })
  dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
  click(panel().reset_options)
  option("preserve", true)
  option("resources", false)
  select(cliff_area)
  confirm()
  phase, ticks = "native-cliffs", game.tick
end

script.on_event(defines.events.on_tick, function()
  if not player then
    remote.call("regenerate-chunk-tests", "unit_tests")
    log("REGENERATE_CHUNK_TEST: half-open/negative boundaries, partial overlap and exact 12,288-chunk limit passed")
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
    assert_checked_defaults()
    assert_quiet_pane()
    assert_skip_modes(false, true)
    assert(panel().content.preserve_creep.style.left_margin == panel().content.enemies.style.left_margin,
      "Biter creep is still indented")
    assert(tonumber(panel().titlebar.tool.tooltip[2]) == 12288, "The tool tooltip does not show the exact 12,288-chunk limit")
    local disabled_chunk_mode = panel().content.protect
    disabled_chunk_mode.state = true
    dispatch(defines.events.on_gui_checked_state_changed, { element = disabled_chunk_mode })
    assert_skip_modes(false, true)
    option("preserve", false)
    option("refill", true)
    assert(not panel().content.refill.state, "A hidden refill option bypassed its dependencies")
    option("enemies", false)
    option("confirm", false)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert(not panel().content.preserve.state and not panel().content.protect.state
      and not panel().content.refill.state and not panel().content.enemies.state
      and not panel().content.confirm_action.state, "Reopening the pane overwrote saved unchecked choices")
    remote.call("regenerate-chunk-tests", "legacy_preservation", player.index, true, nil, false)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert_skip_modes(false, true)
    assert(panel().content.preserve_creep.state and panel().content.refill.state and panel().content.preserve_scorch.state,
      "Upgrading old settings discarded preservation defaults")
    remote.call("regenerate-chunk-tests", "legacy_preservation", player.index, false, true, true)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert_skip_modes(false, true)
    remote.call("regenerate-chunk-tests", "legacy_preservation", player.index, false, false, true)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert_skip_modes(true, false)
    remote.call("regenerate-chunk-tests", "legacy_preservation", player.index, false, false, false)
    dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
    assert_skip_modes(false, false)
    click(panel().reset_options)
    assert_checked_defaults()
    assert_quiet_pane()
    assert(panel().titlebar.tool.type == "sprite-button" and panel().titlebar.tool.sprite == "item/" .. TOOL,
      "The pane tool button does not use the regeneration icon")
    assert(panel().content.children[1] == panel().content.enemies and not panel().content.generation_heading,
      "The removed surface label or generation heading is still shown")
    assert(panel().children[#panel().children] == panel().reset_options
      and panel().reset_options.caption[1] == "rct.reset-options",
      "Reset options is not the bottom button in the pane")
    assert_skip_modes(false, true)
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
    select({ left_top = { x = 1280, y = 1280 }, right_bottom = { x = 1312, y = 1312 } })
    assert_blocked_confirmation("rct.confirm-no-eligible", 0, 0, 1)
    assert(panel().content.confirmation.blocked_hint.caption[1] == "rct.confirm-ungenerated-hint",
      "Ungenerated-chunk confirmation does not explain selecting generated chunks")
    click(panel().content.confirmation.actions.cancel)
    option("protect", true)
    assert_skip_modes(true, false)
    local disabled_tile_mode = panel().content.preserve
    disabled_tile_mode.state = true
    dispatch(defines.events.on_gui_checked_state_changed, { element = disabled_tile_mode })
    assert_skip_modes(true, false)
    chest = assert(surface.create_entity({ name = "steel-chest", position = { 132, 152 }, force = player.force }))
    select()
    local preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.structures == 1,
      "Full reset did not protect player structures")
    assert_blocked_confirmation("rct.confirm-no-eligible", 0, 1, 0)
    click(panel().content.confirmation.actions.cancel)
    assert(chest.valid and not remote.call("regenerate-chunk-tests", "job"), "Cancel destroyed a structure")
    option("preserve", true)
    assert_skip_modes(false, true)
    assert(panel().content.refill.visible and panel().content.refill.enabled, "Preservation did not expose resource refill")
    option("refill", true)
    assert(not panel().content.protect.enabled, "Tile skipping did not disable the opposing chunk mode")
    option("protect", true)
    assert_skip_modes(true, false)
    assert(not panel().content.refill.visible and not panel().content.refill.state,
      "Whole-chunk skipping did not clear and hide refill")
    assert(panel().content.preserve_creep.enabled and panel().content.preserve_creep.visible
      and panel().content.preserve_creep.state, "Structure protection incorrectly disabled creep preservation")
    option("protect", false)
    assert_skip_modes(false, false)
    option("preserve", true)
    assert_skip_modes(false, true)
    option("protect", true)
    assert_skip_modes(true, false)
    select()
    preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.structures == 1,
      "Unchecked preservation options bypassed enabled chunk protection")
    option("protect", false)
    local character = assert(surface.create_entity({ name = "character", position = { 132, 152 }, force = player.force }))
    select()
    preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 0 and preview.skipped.players == 1, "Override allowed a character chunk to be erased")
    assert_blocked_confirmation("rct.confirm-no-eligible", 1, 0, 0)
    assert(panel().content.confirmation.blocked_hint.caption[1] == "rct.confirm-players-hint",
      "Player-protected confirmation does not explain moving the physical character")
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
    option("preserve_creep", false)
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

  if phase == "feedback-idle" then
    if game.tick - ticks < 2 then return end
    assert_quiet_pane()
    assert(not remote.call("regenerate-chunk-tests", "feedback", player.index).worker,
      "An idle pane left its tick worker registered")
    start_feedback_test()
    return
  end

  if phase == "feedback-timeout" then
    local elapsed = game.tick - ticks
    assert(elapsed <= 920, "Panel feedback did not expire within its bounded test")
    if elapsed == 300 then
      select({ left_top = { x = 0, y = 0 }, right_bottom = { x = 0, y = 32 } })
      local feedback = remote.call("regenerate-chunk-tests", "feedback", player.index)
      assert(panel().content.status.caption[1] == "rct.empty-selection" and feedback.expires == game.tick + 600,
        "New action feedback did not replace the message and restart the timer")
      feedback_deadline = feedback.expires
    elseif elapsed == 350 then
      click(panel().titlebar.close)
    elseif elapsed == 450 then
      dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
      assert(panel().content.status.visible and panel().content.status.caption[1] == "rct.empty-selection"
        and remote.call("regenerate-chunk-tests", "feedback", player.index).expires == feedback_deadline,
        "Reopening the pane lost or extended unexpired feedback")
    elseif game.tick == feedback_first_deadline then
      assert(panel().content.status.visible and panel().content.status.caption[1] == "rct.empty-selection",
        "Replacement feedback expired at the old message's deadline")
    elseif elapsed == 899 then
      assert(panel().content.status.visible and remote.call("regenerate-chunk-tests", "feedback", player.index).worker,
        "Feedback disappeared before the 600-tick deadline")
      click(panel().titlebar.close)
    elseif elapsed == 901 then
      local feedback = remote.call("regenerate-chunk-tests", "feedback", player.index)
      assert(not feedback.message and not feedback.expires and not feedback.worker and feedback.expired_at == feedback_deadline,
        "Closed-pane feedback did not expire at exactly 600 ticks or left an idle worker")
      dispatch(defines.events.on_lua_shortcut, { prototype_name = TOOL })
      assert_quiet_pane()
      log("REGENERATE_CHUNK_TEST: action feedback expires at exactly 600 ticks, replacement resets the deadline, reopening does not extend it and no idle worker remains")
      finish()
    end
    return
  end

  if phase == "miner-warmup" or phase == "miner-after-reset" then
    harvest_miner()
    if game.tick - ticks < 240 then return end
    if phase == "miner-warmup" then
      assert(operating_harvested > 0 and operating_drill.mining_target == operating_target
        and operating_drill.drop_target == operating_belt, "The powered drill was not producing into its belt before regeneration")
      select()
      confirm()
      phase, ticks = "miner-reset", game.tick
    else
      assert(operating_harvested > 0 and operating_drill.valid and operating_belt.valid
        and operating_drill.mining_target and operating_drill.drop_target == operating_belt,
        "A preserved drill stopped producing after regeneration despite an empty output belt")
      assert(operating_drill.direction == defines.direction.north and operating_belt.direction == defines.direction.north,
        "Reconnecting the drill changed its direction or its belt")
      log("REGENERATE_CHUNK_TEST: preserved powered mining drill reconnects to regenerated resources and continues output to an empty belt without rebuilding")
      start_rail_test()
    end
    return
  end

  assert(game.tick - ticks < 120, "Regeneration test job did not finish")
  local job = remote.call("regenerate-chunk-tests", "job")
  if job then
    if phase == "rail-regenerated" and job.phase == "finish" and not rail_soft_added then
      local position = protected_rail.position
      surface.create_decoratives({ check_collision = false, decoratives = {
        { name = "rct-test-rail-rock", position = position, amount = 1 },
        { name = "rct-test-rail-rock", position = { x = position.x + 1, y = position.y }, amount = 1 },
        { name = "rct-test-rail-grass", position = position, amount = 2 },
        { name = "rct-test-rail-rock", position = { 156, 156 }, amount = 1 }
      } })
      assert(surface.create_entity({ name = "rct-test-rock", position = position, force = "neutral",
        enable_tree_removal = false, enable_cliff_removal = false }))
      local hard = #surface.find_decoratives_filtered({ area = protected_rail.bounding_box, name = "rct-test-rail-rock" })
      local rocks = surface.count_entities_filtered({ area = protected_rail.bounding_box, name = "rct-test-rock" })
      assert(hard >= 2 and rocks > 0, "The generation-stage fixture did not create rail overlaps")
      rail_soft_added = true
    end
    if phase == "player-skipped-preview" and panel().content.status.caption[1] == "rct.progress" then
      assert_player_skip_summary(4, 3, 1)
      player_skip_progress = true
    end
    for _, index in ipairs({ job.reference, job.cliff_reference }) do
      if index then assert(player.force.get_surface_hidden(game.surfaces[index]), "A temporary reference surface is visible") end
    end
    return
  end
  for _, candidate in pairs(game.surfaces) do
    assert(not candidate.name:find("regenerate-chunk-tool-refill-reference-", 1, true)
      and not candidate.name:find("regenerate-chunk-tool-cliff-reference-", 1, true),
      "A temporary reference surface remained after completion")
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
    assert(#owned_decoratives(selected_area) == 0, "Excluded decoratives remain in the selected chunk")
    assert(player.force.is_chunk_charted(surface, selected_chunk), "The regenerated chunk was not chart-refreshed")
    assert_neighbor()
    log("REGENERATE_CHUNK_TEST: full reset restores real generated terrain, filters natural categories and refreshes the chart")
    click(panel().reset_options)
    assert_checked_defaults()
    log("REGENERATE_CHUNK_TEST: mutually exclusive, equally aligned skip modes merge player entity/tile preservation and migrate saved choices safely")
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
    option("preserve", true)
    option("refill", false)
    select()
    confirm()
    phase, ticks = "player-tiles-full", game.tick
  elseif phase == "player-tiles-full" then
    assert_player_tiles()
    assert_neighbor()
    log("REGENERATE_CHUNK_TEST: tile-skipping keeps existing ore under player tiles while excluding new natural growth and decoratives")
    click(panel().reset_options)
    assert_checked_defaults()
    option("preserve", false)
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
    option("preserve", true)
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
    log("REGENERATE_CHUNK_TEST: checked refill restores exact finite/infinite amounts and never reduces richer deposits")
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
    option("preserve", true)
    assert(panel().content.preserve.state and panel().content.refill.visible and panel().content.refill.enabled
      and not panel().content.refill.state, "Merged tile skipping did not retain the unchecked refill setting")
    select()
    confirm()
    phase, ticks = "tile-only-resources", game.tick
  elseif phase == "tile-only-resources" then
    covered_ore = assert(surface.find_entities_filtered({ name = "rct-test-ore", position = tiled_resource_positions.ore, radius = 0.01 })[1],
      "Tile skipping erased existing ore without a building")
    covered_oil = assert(surface.find_entities_filtered({ name = "rct-test-oil", position = tiled_resource_positions.oil, radius = 0.01 })[1],
      "Tile skipping erased existing oil without a building")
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
      "Tile-skipping refill did not restore exact finite/infinite amounts")
    local exhausted = assert(surface.find_entities_filtered({
      name = "rct-test-ore", position = vanished_resource_position, radius = 0.01
    })[1], "Refill did not restore an already-vanished deposit on paving")
    assert(exhausted.amount == fresh_amounts.ore, "An exhausted deposit did not receive its fresh generator amount")
    local exhausted_oil = assert(surface.find_entities_filtered({
      name = "rct-test-oil", position = vanished_oil_position, radius = 0.01
    })[1], "Refill did not restore exhausted oil on paving")
    assert(exhausted_oil.amount == math.max(vanished_oil_amount, vanished_oil_initial)
      and exhausted_oil.initial_amount == vanished_oil_initial, "Restored exhausted oil has the wrong amounts")
    log("REGENERATE_CHUNK_TEST: tile-only ore and oil retain remaining amounts with refill off and refill when checked")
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
    option("protect", true)
    assert(not panel().content.refill.visible and not panel().content.refill.state,
      "Disabling the last preservation option did not clear and hide refill")
    select()
    confirm()
    chest = assert(surface.create_entity({ name = "steel-chest", position = { 132, 152 }, force = player.force }))
    phase, ticks = "recheck", game.tick
  elseif phase == "recheck" then
    assert(chest.valid, "A newly built structure was not protected at execution time")
    assert(tonumber(panel().content.status.caption[4]) == 1 and tonumber(panel().content.status.caption[8]) == 0,
      "A structure skip was incorrectly reported as a player skip")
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
    option("preserve", true)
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
    assert(#owned_decoratives(uranium_area) == 0,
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
  elseif phase == "native-cliffs" then
    assert(assert_cliffs() > 0 and tonumber(panel().content.status.caption[6]) > 0,
      "Entity preservation did not restore missing native cliffs")
    log("REGENERATE_CHUNK_TEST: five cliff chunks across two batches preserve buildings/paving and exactly match native end caps")
    select(cliff_area)
    confirm()
    phase, ticks = "native-cliffs-repeat", game.tick
  elseif phase == "native-cliffs-repeat" then
    assert_cliffs()
    assert(tonumber(panel().content.status.caption[6]) == 0, "Repeated cliff restoration created duplicate pieces")
    option("cliffs", false)
    for _, entity in pairs(cliff_reference.find_entities_filtered({ area = cliff_area, type = "cliff" })) do
      if entity.valid and entity.position.x >= cliff_area.left_top.x and entity.position.x < cliff_area.right_bottom.x
        and entity.position.y >= cliff_area.left_top.y and entity.position.y < cliff_area.right_bottom.y then
        assert(entity.destroy({ do_cliff_correction = true }))
      end
    end
    select(cliff_area)
    confirm()
    assert(not remote.call("regenerate-chunk-tests", "job").reference, "Cliffs-off/refill-off unexpectedly creates a reference")
    phase, ticks = "native-cliffs-disabled", game.tick
  elseif phase == "native-cliffs-disabled" then
    assert_cliffs()
    for _, entity in pairs(surface.find_entities_filtered({ area = cliff_area, type = "cliff" })) do
      assert(entity.position.x < cliff_area.left_top.x or entity.position.x >= cliff_area.right_bottom.x
        or entity.position.y < cliff_area.left_top.y or entity.position.y >= cliff_area.right_bottom.y,
        "An excluded cliff remains in the selected chunks")
    end
    log("REGENERATE_CHUNK_TEST: repeated cliff restoration is idempotent; disabled cliffs use correct native neighboring end caps")
    start_water_resources()
  elseif phase == "water-entities" then
    assert_water_resources(true)
    add_water_resource_artifacts()
    water_supported_amount = 100
    option("refill", true)
    select()
    confirm()
    phase, ticks = "water-refill", game.tick
  elseif phase == "water-refill" then
    assert_water_resources(true)
    option("preserve", true)
    select()
    confirm()
    phase, ticks = "water-both", game.tick
  elseif phase == "water-both" then
    assert_water_resources(true)
    for _, building in ipairs(water_buildings) do assert(building.destroy()) end
    add_water_resource_artifacts()
    option("preserve", true)
    select()
    confirm()
    phase, ticks = "water-tiles", game.tick
  elseif phase == "water-tiles" then
    assert_water_resources(false)
    log("REGENERATE_CHUNK_TEST: native water occlusion wins over landfill/buildings, refill and tile-only preservation; inventories and tile layers remain intact")
    start_creep_tests()
  elseif phase == "creep-broader-cleared" then
    assert_creep({})
    assert(#owned_decoratives(creep_area, { "light-mud-decal", "dark-mud-decal" }) > 0
      and #owned_decoratives(creep_area, "rct-test-decoration") > 0,
      "Creep exclusion removed unrelated mud or grass decoratives")
    log("REGENERATE_CHUNK_TEST: unchecked creep with enemies off removes nest-area plants/stumps and mushroom/lichen decals but keeps ordinary mud")
    add_creep()
    option("preserve_creep", true)
    select(creep_area)
    confirm()
    phase, ticks = "creep-kept", game.tick
  elseif phase == "creep-kept" then
    assert_creep(creep_expected)
    assert(#owned_decoratives(creep_area, "rct-test-decoration") > 0,
      "Creep preservation removed unrelated decoratives")
    log("REGENERATE_CHUNK_TEST: creep preservation across two batches keeps exact positions/amounts without new creep or neighbor changes")
    option("preserve_creep", false)
    option("enemies", true)
    select(creep_area)
    confirm()
    phase, ticks = "creep-cleared", game.tick
  elseif phase == "creep-cleared" then
    assert_creep({})
    assert(surface.count_entities_filtered({ area = creep_area, type = "unit-spawner" }) > 0
      and #owned_decoratives(creep_area, "rct-test-decoration") > 0,
      "Creep exclusion incorrectly removed enabled enemies or unrelated decoratives")
    add_creep()
    surface.set_tiles({ { name = "concrete", position = { 130, 130 } } }, false, false, false)
    creep_building = assert(surface.create_entity({ name = "steel-chest", position = { 200, 144 }, force = player.force }))
    creep_building.insert({ name = "iron-plate", count = 50 })
    option("preserve", true)
    option("decoratives", false)
    option("enemies", false)
    option("preserve_creep", true)
    select(creep_area)
    confirm()
    phase, ticks = "creep-entities", game.tick
  elseif phase == "creep-entities" then
    assert_creep(creep_expected)
    assert(#owned_decoratives(creep_area, "rct-test-decoration") == 0,
      "Preserve biter creep restored unrelated excluded decoratives")
    assert(creep_building.valid and creep_building.get_item_count("iron-plate") == 50
      and surface.get_tile(130, 130).name == "concrete", "Creep preservation changed a player building or tile")
    log("REGENERATE_CHUNK_TEST: creep exclusion is independent of enemies; in-place preservation retains existing creep over protected tiles while other decoratives stay excluded")
    local settings = surface.map_gen_settings
    settings.autoplace_settings.decorative = { treat_missing_as_default = false,
      settings = { ["enemy-decal"] = {}, ["enemy-decal-transparent"] = {}, ["worms-decal"] = {} } }
    surface.map_gen_settings = settings
    option("decoratives", true)
    select(creep_area)
    confirm()
    phase, ticks = "creep-settings", game.tick
  elseif phase == "creep-settings" then
    assert_creep(creep_expected)
    assert(#owned_decoratives(creep_area, "rct-test-decoration") == 0,
      "Creep handling ignored the surface's decorative generation settings")
    start_player_skip_tests()
  elseif phase == "player-skipped-preview" then
    assert_player_skip_summary(4, 3, 1)
    assert(tonumber(panel().content.status.caption[2]) == 1 and player_skip_progress,
      "Progress or completion did not distinguish the regenerated chunk from preview skips")
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 176, 144 } })
    assert(player.physical_surface == surface and player.physical_position.x < 160,
      "The remote-view fixture did not leave the player's physical character in the protected chunk")
    option("confirm", false)
    select({ left_top = selected_area.left_top, right_bottom = { x = 224, y = 160 } })
    assert(remote.call("regenerate-chunk-tests", "job") and not panel().content.confirmation,
      "Confirmation-off did not start the mixed-skip job directly")
    phase, ticks = "player-skipped-immediate", game.tick
  elseif phase == "player-skipped-immediate" then
    assert_player_skip_summary(3, 2, 1)
    assert(tonumber(panel().content.status.caption[2]) == 1, "Confirmation-off counted a protected chunk as regenerated")
    assert(player_skip_character.teleport({ 208, 148 }, surface))
    option("confirm", true)
    select({ left_top = selected_area.left_top, right_bottom = { x = 192, y = 160 } })
    local preview = assert(remote.call("regenerate-chunk-tests", "pending", player.index))
    assert(preview.count == 2 and preview.skipped.players == 0,
      "The runtime player-skip fixture was already protected at selection time")
    confirm()
    assert(player_skip_character.teleport({ 132, 140 }, surface))
    phase, ticks = "player-skipped-runtime", game.tick
  elseif phase == "player-skipped-runtime" then
    assert_player_skip_summary(2, 1, 1)
    assert(tonumber(panel().content.status.caption[2]) == 1, "A player entering after confirmation was counted as processed")
    log("REGENERATE_CHUNK_TEST: final/progress counts include preview player/structure/ungenerated skips and runtime physical-player skips, including remote view and confirmation-off")
    start_nuclear_tests()
  elseif phase == "nuclear-full-kept" then
    nuclear_mark = assert(surface.find_entities_filtered({
      name = "huge-scorchmark", position = { 136, 136 }, radius = 0.01
    })[1], "A full reset lost an existing nuclear scorch mark")
    assert(not nuclear_mark.corpse_expires, "A restored nuclear scorch mark lost its fade setting")
    for _, position in ipairs(nuclear_tiles) do
      assert(surface.get_tile(position).name == "nuclear-ground", "A full reset erased existing nuclear terrain")
    end
    assert_nuclear_decoratives(selected_area, nuclear_expected_decoratives)
    assert_nuclear_neighbor()
    assert(surface.count_entities_filtered({ area = selected_area, name = "rct-test-remnant" }) == 0
      and #owned_decoratives(selected_area, "rct-test-decoration") == 0,
      "Scorch preservation restored unrelated excluded natural features")
    nuclear_building = assert(surface.create_entity({ name = "steel-chest", position = { 150, 154 }, force = player.force }))
    nuclear_building.insert({ name = "iron-plate", count = 50 })
    nuclear_paving = { x = 148, y = 152 }
    surface.set_tiles({ { name = "concrete", position = nuclear_paving } }, false, false, false)
    surface.set_hidden_tile(nuclear_paving, "nuclear-ground")
    surface.set_double_hidden_tile(nuclear_paving, "grass-1")
    assert(nuclear_mark.valid, "The paving fixture removed the nuclear mark before regeneration")
    ordinary_scorch = assert(surface.create_entity({ name = "small-scorchmark", position = { 154, 134 }, force = "neutral" }))
    option("preserve", true)
    select()
    confirm()
    new_nuclear_mark = assert(surface.create_entity({ name = "huge-scorchmark-tintable", position = { 154, 145 }, force = "neutral" }))
    surface.create_decoratives({ check_collision = false,
      decoratives = { { name = "nuclear-ground-patch", position = { 156, 156 }, amount = 4 } } })
    phase, ticks = "nuclear-tiles-kept", game.tick
  elseif phase == "nuclear-tiles-kept" then
    assert(nuclear_mark.valid and not nuclear_mark.corpse_expires and ordinary_scorch.valid,
      "In-place scorch preservation changed marks: original valid=" .. tostring(nuclear_mark.valid)
        .. ", current nuclear count=" .. surface.count_entities_filtered({ area = selected_area, name = "huge-scorchmark" })
        .. ", ordinary valid=" .. tostring(ordinary_scorch.valid))
    assert(not new_nuclear_mark.valid, "Nuclear preservation retained a mark created after the operation started")
    assert_nuclear_decoratives(selected_area, nuclear_expected_decoratives)
    assert_nuclear_neighbor()
    assert(surface.get_tile(nuclear_paving).name == "concrete"
      and surface.get_tile(nuclear_paving).hidden_tile == "nuclear-ground",
      "Combined tile skipping lost paving or existing hidden nuclear terrain")
    option("preserve_scorch", false)
    option("other", true)
    option("decoratives", true)
    select()
    confirm()
    phase, ticks = "nuclear-tiles-cleared", game.tick
  elseif phase == "nuclear-tiles-cleared" then
    assert(not nuclear_mark.valid and ordinary_scorch.valid, "Nuclear exclusion erased an unrelated scorch mark or retained nuclear marks")
    assert_nuclear_decoratives(selected_area, {})
    assert_nuclear_neighbor()
    for _, position in ipairs(nuclear_tiles) do
      assert(surface.get_tile(position).name == nuclear_natural_tiles[tile_key(position)],
        "Clearing nuclear terrain did not restore the native generator's tile")
    end
    assert(nuclear_building.valid and nuclear_building.get_item_count("iron-plate") == 50
      and surface.get_tile(nuclear_paving).name == "concrete"
      and surface.get_tile(nuclear_paving).hidden_tile ~= "nuclear-ground"
      and surface.get_tile(nuclear_paving).double_hidden_tile == "grass-1",
      "Clearing nuclear residue changed a building, inventory or paving")
    assert(surface.count_entities_filtered({ area = selected_area, name = "rct-test-remnant" }) > 0
      and #owned_decoratives(selected_area, "rct-test-decoration") > 0,
      "The nuclear checkbox suppressed enabled unrelated natural features")
    assert(nuclear_building.destroy())
    add_nuclear_residue()
    option("preserve", false)
    select()
    confirm()
    phase, ticks = "nuclear-full-cleared", game.tick
  elseif phase == "nuclear-full-cleared" then
    assert(not nuclear_mark.valid and surface.count_entities_filtered({ area = selected_area, name = "huge-scorchmark" }) == 0,
      "A full reset retained excluded nuclear scorch marks")
    assert_nuclear_decoratives(selected_area, {})
    assert_nuclear_neighbor()
    for _, position in ipairs(nuclear_tiles) do
      assert(surface.get_tile(position).name == nuclear_natural_tiles[tile_key(position)], "Full reset retained nuclear terrain")
    end
    log("REGENERATE_CHUNK_TEST: nuclear scorch checkbox preserves or clears native entities, decals and terrain independently; buildings, paving and unselected residue remain safe")
    start_unsafe_scorch_test()
  elseif phase == "nuclear-unsafe-clear" then
    assert(nuclear_building.valid and nuclear_building.get_item_count("iron-plate") == 50
      and surface.get_tile(132, 132).name == "nuclear-ground" and tonumber(panel().content.status.caption[2]) == 0,
      "Unsafe scorch removal put water under a preserved player building")
    log("REGENERATE_CHUNK_TEST: unsafe nuclear-ground removal is reported once as a failed chunk, without overwriting a preserved building")
    start_mining_test()
  elseif phase == "miner-reset" then
    assert(not operating_target.valid and operating_drill.valid and operating_belt.valid,
      "The mining fixture did not replace its resource while preserving the drill and its belt")
    operating_harvested = 0
    phase, ticks = "miner-after-reset", game.tick
  elseif phase == "rail-regenerated" then
    assert(protected_rail.valid and protected_rail.direction == defines.direction.north and rail_soft_added,
      "Regeneration changed the player rail or did not exercise rail cleanup")
    assert(#surface.find_decoratives_filtered({ area = protected_rail.bounding_box, name = "rct-test-rail-rock" }) == 0,
      "Regenerated hard rock decorations overlap the preserved rail")
    assert(surface.count_entities_filtered({ area = protected_rail.bounding_box, name = "rct-test-rock" }) == 0,
      "Regenerated natural rock entities overlap the preserved rail")
    assert(#surface.find_decoratives_filtered({ area = protected_rail.bounding_box, name = "rct-test-rail-grass" }) > 0,
      "Rail cleanup incorrectly removed soft grass")
    assert(#owned_decoratives(selected_area, "rct-test-rail-rock") > 0
      and surface.count_entities_filtered({ area = selected_area, name = "rct-test-rock" }) > 0,
      "Rail cleanup removed natural rocks from the entire chunk")
    log("REGENERATE_CHUNK_TEST: hard decorations and rock entities are excluded from preserved rails while soft grass and nearby rocks remain")
    check_disabled_confirm_reasons()
    phase, ticks = "feedback-idle", game.tick
  end
end)
