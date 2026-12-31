local M = {}
local cliffs = require("scripts.cliffs")
local scorch = require("scripts.scorch")
M.limit = 12288
M.categories = { "enemies", "trees", "rocks", "cliffs", "resources", "decoratives", "other" }
local BATCH_SIZE = 4
local rail_types = {
  ["straight-rail"] = true, ["half-diagonal-rail"] = true, ["curved-rail-a"] = true, ["curved-rail-b"] = true,
  ["legacy-straight-rail"] = true, ["legacy-curved-rail"] = true,
  ["elevated-straight-rail"] = true, ["elevated-half-diagonal-rail"] = true,
  ["elevated-curved-rail-a"] = true, ["elevated-curved-rail-b"] = true
}
local player_tile_types = {}
local creep_names = { "enemy-decal", "enemy-decal-transparent", "worms-decal", "shroom-decal",
  "lichen-decal", "red-croton", "red-pita", "muddy-stump" }
local creep_types = {}
for _, name in ipairs(creep_names) do creep_types[name] = true end

function M.defaults()
  local options = { protect = false, preserve = true, preserve_tiles = true, preserve_creep = true,
    preserve_scorch = true, refill = true, confirm = true }
  for _, category in ipairs(M.categories) do options[category] = true end
  return options
end

function M.copy_options(options)
  local result = {
    protect = options.protect or options.preserve,
    preserve = options.preserve,
    preserve_tiles = options.preserve,
    preserve_creep = options.preserve_creep ~= false,
    preserve_scorch = options.preserve_scorch ~= false,
    refill = options.resources and options.preserve and options.refill or false,
    confirm = options.confirm
  }
  for _, category in ipairs(M.categories) do result[category] = options[category] end
  return result
end

function M.area(chunk)
  return {
    left_top = { x = chunk.x * 32, y = chunk.y * 32 },
    right_bottom = { x = (chunk.x + 1) * 32, y = (chunk.y + 1) * 32 }
  }
end

local function inside(position, chunk)
  return math.floor(position.x / 32) == chunk.x and math.floor(position.y / 32) == chunk.y
end

local function chunk_key(position)
  return position.x .. "," .. position.y
end

local function capture_decoratives(surface, chunk, names)
  local snapshot = {}
  for _, decorative in pairs(surface.find_decoratives_filtered({ area = M.area(chunk), name = names })) do
    if inside(decorative.position, chunk) then
      local amount = decorative.amount
      while amount > 0 do
        local part = math.min(amount, 255)
        snapshot[#snapshot + 1] = { name = decorative.decorative.name, position = decorative.position, amount = part }
        amount = amount - part
      end
    end
  end
  return snapshot
end

local function restore_decoratives(surface, chunk, preserve, snapshot, names)
  -- Jobs saved before this option have no snapshot; do not change their creep behavior.
  if snapshot == nil and preserve ~= false then return end
  for _, decorative in pairs(surface.find_decoratives_filtered({ area = M.area(chunk), name = names })) do
    if inside(decorative.position, chunk) then
      surface.destroy_decoratives({ position = decorative.position, name = decorative.decorative.name })
    end
  end
  if preserve and snapshot and #snapshot > 0 then
    surface.create_decoratives({ check_collision = false, decoratives = snapshot })
  end
end

local function position_key(position)
  return chunk_key({ x = math.floor(position.x / 32), y = math.floor(position.y / 32) })
end

local function player_tile_type(name)
  if not name then return false end
  if player_tile_types[name] ~= nil then return player_tile_types[name] end
  local prototype = prototypes.tile[name]
  if not prototype then return false end
  local items = prototype.items_to_place_this
  local placed = (items ~= nil and #items > 0) or prototype.is_foundation
  player_tile_types[name] = placed
  return placed
end

local function player_tile(tile)
  return player_tile_type(tile.name) or player_tile_type(tile.hidden_tile) or player_tile_type(tile.double_hidden_tile)
end

local function landfill_tile_type(name)
  return name == "landfill" or (name and prototypes.tile[name] and prototypes.tile[name].is_foundation)
end

local function landfill_tile(tile)
  return landfill_tile_type(tile.name) or landfill_tile_type(tile.hidden_tile) or landfill_tile_type(tile.double_hidden_tile)
end

local function capture_player_tiles(surface, chunk)
  local snapshot = { tiles = {}, positions = {} }
  for _, tile in pairs(surface.find_tiles_filtered({ area = M.area(chunk) })) do
    if inside(tile.position, chunk) and player_tile(tile) then
      local saved = {
        name = tile.name,
        position = tile.position,
        hidden = tile.hidden_tile,
        double_hidden = tile.double_hidden_tile
      }
      snapshot.tiles[#snapshot.tiles + 1] = saved
      snapshot.positions[chunk_key(tile.position)] = saved
    end
  end
  return snapshot
end

local function restore_player_tiles(surface, snapshot)
  if not snapshot or #snapshot.tiles == 0 then return end
  local tiles = {}
  for _, saved in ipairs(snapshot.tiles) do
    if surface.get_tile(saved.position).name ~= saved.name then
      tiles[#tiles + 1] = { name = saved.name, position = saved.position }
    end
  end
  if #tiles > 0 then surface.set_tiles(tiles, false, false, false) end
  for _, saved in ipairs(snapshot.tiles) do
    local tile = surface.get_tile(saved.position)
    if tile.hidden_tile ~= saved.hidden then surface.set_hidden_tile(saved.position, saved.hidden) end
    if tile.double_hidden_tile ~= saved.double_hidden then surface.set_double_hidden_tile(saved.position, saved.double_hidden) end
  end
end

local function preserved_position(surface, position, snapshots)
  local tile_position = { x = math.floor(position.x), y = math.floor(position.y) }
  local snapshot = snapshots and snapshots[position_key(tile_position)]
  if snapshot and snapshot.positions[chunk_key(tile_position)] then return true end
  return player_tile(surface.get_tile(tile_position.x, tile_position.y))
end

local function overlaps_preserved_tiles(surface, entity, snapshots)
  if entity.type == "cliff" then return cliffs.overlaps_tiles(surface, entity, player_tile) end
  if preserved_position(surface, entity.position, snapshots) then return true end
  local box = entity.bounding_box
  for x = math.floor(box.left_top.x), math.ceil(box.right_bottom.x) - 1 do
    for y = math.floor(box.left_top.y), math.ceil(box.right_bottom.y) - 1 do
      if preserved_position(surface, { x = x, y = y }, snapshots) then return true end
    end
  end
  return false
end

function M.category(prototype, force_name)
  local kind, name = prototype.type, prototype.name
  if scorch.is_entity(name) then return end
  if force_name == "enemy" or kind == "unit-spawner" or kind == "unit" or kind == "spider-unit" or kind == "segmented-unit"
    or (kind == "turret" and prototype.autoplace_specification) then
    return "enemies"
  elseif kind == "tree" or kind == "plant" then
    return "trees"
  elseif kind == "cliff" then
    return "cliffs"
  elseif kind == "resource" then
    return "resources"
  elseif kind == "simple-entity" and (name:find("rock", 1, true) or name:find("stromatolite", 1, true)) then
    return "rocks"
  elseif prototype.autoplace_specification then
    return "other"
  end
end

local function enabled_by_generator(map, prototype)
  local spec = prototype.autoplace_specification
  if not spec then return false end
  local settings = map.autoplace_settings and map.autoplace_settings.entity
  local entry = settings and settings.settings[prototype.name]
  if settings and not entry and not settings.treat_missing_as_default then return false end
  if entry and (entry.frequency == 0 or entry.size == 0 or entry.richness == 0) then return false end
  if spec.control then
    local control = map.autoplace_controls and map.autoplace_controls[spec.control]
    if not control and not map.default_enable_all_autoplace_controls then return false end
    if control and (control.frequency == 0 or control.size == 0 or control.richness == 0) then return false end
  end
  return true
end

function M.catalog(surface)
  local result = {}
  local map = surface.map_gen_settings
  for _, category in ipairs(M.categories) do result[category] = {} end
  for name, prototype in pairs(prototypes.entity) do
    if enabled_by_generator(map, prototype) then
      local category = M.category(prototype)
      if category then result[category][#result[category] + 1] = name end
    end
  end
  for _, names in pairs(result) do table.sort(names) end
  return result
end

function M.protection(surface, chunk, options)
  for _, player in pairs(game.players) do
    if player.physical_surface.index == surface.index and inside(player.physical_position, chunk) then
      return "players"
    end
  end
  local entities = surface.find_entities_filtered({ area = M.area(chunk) })
  for _, entity in pairs(entities) do
    if entity.type == "character" then return "players" end
    if options.protect and not options.preserve and entity.force.name ~= "neutral"
      and entity.force.name ~= "enemy" then
      return "structures"
    end
  end
end

function M.prepare(surface, area, options)
  if surface.platform then return nil, "platform" end
  if area.right_bottom.x <= area.left_top.x or area.right_bottom.y <= area.left_top.y then
    return nil, "empty-selection"
  end
  local left, top = math.floor(area.left_top.x / 32), math.floor(area.left_top.y / 32)
  local right, bottom = math.ceil(area.right_bottom.x / 32) - 1, math.ceil(area.right_bottom.y / 32) - 1
  local count = (right - left + 1) * (bottom - top + 1)
  if count > M.limit then return nil, "too-large" end
  local plan = {
    surface = surface,
    chunks = {},
    options = M.copy_options(options),
    selected = count,
    skipped = { players = 0, structures = 0, ungenerated = 0 }
  }
  for x = left, right do
    for y = top, bottom do
      local chunk = { x = x, y = y }
      if not surface.is_chunk_generated(chunk) then
        plan.skipped.ungenerated = plan.skipped.ungenerated + 1
      else
        local protected = M.protection(surface, chunk, options)
        if protected then
          plan.skipped[protected] = plan.skipped[protected] + 1
        else
          plan.chunks[#plan.chunks + 1] = chunk
        end
      end
    end
  end
  return plan
end

local function natural_entity(entity)
  return entity.force.name == "neutral" or entity.force.name == "enemy"
end

local function beneath_player_entity(surface, resource)
  local area = resource.bounding_box
  for _, entity in pairs(surface.find_entities_filtered({ area = area })) do
    if entity.force.name ~= "neutral" and entity.force.name ~= "enemy" then
      local box = entity.bounding_box
      if box.left_top.x < area.right_bottom.x and box.right_bottom.x > area.left_top.x
        and box.left_top.y < area.right_bottom.y and box.right_bottom.y > area.left_top.y then
        return true
      end
    end
  end
  return false
end

local function overlaps_player_building(surface, area, soft)
  for _, entity in pairs(surface.find_entities_filtered({ area = area })) do
    if entity.force.name ~= "neutral" and entity.force.name ~= "enemy" then
      local prototype = entity.prototype
      if prototype.remove_decoratives == "true" then return true end
      if prototype.remove_decoratives == "automatic" and prototype.is_building
        and not (soft and rail_types[entity.type]) then
        return true
      end
    end
  end
  return false
end

local function decorative_area(decorative)
  local box, position = decorative.decorative.collision_box, decorative.position
  return { left_top = { x = position.x + box.left_top.x, y = position.y + box.left_top.y },
    right_bottom = { x = position.x + box.right_bottom.x, y = position.y + box.right_bottom.y },
    orientation = box.orientation }
end

local function resource_key(name, position)
  return name .. ":" .. chunk_key(position)
end

local function water_occludes_resource(snapshot, name, position)
  if not snapshot or not snapshot.water_positions then return false end
  local tile_position = { x = math.floor(position.x), y = math.floor(position.y) }
  return snapshot.water_positions[chunk_key(tile_position)]
    and not snapshot.native_water_resources[resource_key(name, position)]
end

local function capture_preservation(surface, chunk, options)
  local snapshot = options.preserve_tiles and capture_player_tiles(surface, chunk) or { tiles = {}, positions = {} }
  snapshot.resources = {}
  if options.resources then
    snapshot.landfill_positions = {}
    for _, tile in pairs(surface.find_tiles_filtered({ area = M.area(chunk) })) do
      if inside(tile.position, chunk) and landfill_tile(tile) then
        snapshot.landfill_positions[#snapshot.landfill_positions + 1] = tile.position
      end
    end
    local snapshots = { [chunk_key(chunk)] = snapshot }
    for _, entity in pairs(surface.find_entities_filtered({ area = M.area(chunk), type = "resource", force = "neutral" })) do
      if inside(entity.position, chunk) and ((options.preserve and beneath_player_entity(surface, entity))
        or (options.preserve_tiles and overlaps_preserved_tiles(surface, entity, snapshots))) then
        snapshot.resources[resource_key(entity.name, entity.position)] = {
          entity = entity,
          name = entity.name,
          position = entity.position,
          amount = entity.amount,
          initial_amount = entity.initial_amount
        }
      end
    end
  end
  return snapshot
end

local function restore_resources(surface, snapshot)
  if not snapshot or not snapshot.resources then return true end
  local success = true
  for _, saved in pairs(snapshot.resources) do
    local entity = saved.entity
    if not entity or not entity.valid then
      entity = surface.find_entities_filtered({ name = saved.name, position = saved.position, radius = 0.01 })[1]
      local prototype = prototypes.entity[saved.name]
      if not entity and prototype and prototype.type == "resource" then
        entity = surface.create_entity({ name = saved.name, position = saved.position, force = "neutral",
          enable_tree_removal = false, enable_cliff_removal = false })
      end
      saved.entity = entity
    end
    if not entity or entity.type ~= "resource" then
      success = false
      log("Regenerate Chunk Tool: could not restore preserved resource " .. saved.name .. " at " .. chunk_key(saved.position))
    else
      entity.amount = saved.amount
      if saved.initial_amount ~= nil and entity.prototype.infinite_resource then
        entity.initial_amount = saved.initial_amount
      end
    end
  end
  return success
end

local function refill_resources(surface, snapshot)
  if not snapshot or not snapshot.resources then return true end
  local finite, names, seen, positions = {}, {}, {}, {}
  for _, saved in pairs(snapshot.resources) do
    if saved.entity and saved.entity.valid and not saved.entity.prototype.infinite_resource then
      local name = "entity:" .. saved.name .. ":richness"
      if not seen[name] then
        seen[name] = true
        names[#names + 1] = name
      end
      finite[#finite + 1] = saved
      -- Resource richness is evaluated at tile coordinates, not at the entity's center.
      positions[#positions + 1] = { x = math.floor(saved.position.x), y = math.floor(saved.position.y) }
    end
  end
  local values = #finite > 0 and surface.calculate_tile_properties(names, positions) or {}
  local targets = {}
  for index, saved in ipairs(finite) do
    local list = values["entity:" .. saved.name .. ":richness"]
    targets[resource_key(saved.name, saved.position)] = list and list[index]
  end
  local success = true
  for key, saved in pairs(snapshot.resources) do
    local entity = saved.entity
    local amount = entity and entity.valid and (entity.prototype.infinite_resource and entity.initial_amount or targets[key])
    if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
      success = false
      log("Regenerate Chunk Tool: no valid fresh amount for preserved resource " .. saved.name .. " at " .. chunk_key(saved.position))
    else
      entity.amount = math.max(entity.amount, math.min(4294967295, math.max(1, math.floor(amount))))
    end
  end
  return success
end

local function hide_reference(surface)
  for _, force in pairs(game.forces) do force.set_surface_hidden(surface, true) end
end

local function reference_occupied(surface)
  for _, player in pairs(game.players) do
    if player.surface == surface or player.physical_surface == surface then return true end
  end
  return surface.count_entities_filtered({ type = "character", limit = 1 }) > 0
end

local function ensure_reference(job, cliff_workspace)
  local field = cliff_workspace and "cliff_reference" or "reference"
  if job[field] and job[field].valid then return job[field] end
  local serial = storage.reference_serial or 0
  local name
  repeat
    serial = serial + 1
    name = (cliff_workspace and "regenerate-chunk-tool-cliff-reference-" or "regenerate-chunk-tool-refill-reference-") .. serial
  until not game.surfaces[name]
  storage.reference_serial = serial
  local reference = game.create_surface(name, job.surface.map_gen_settings)
  reference.generate_with_lab_tiles = cliff_workspace or job.surface.generate_with_lab_tiles
  for property in pairs(prototypes.surface_property) do
    reference.set_property(property, job.surface.get_property(property))
  end
  hide_reference(reference)
  job[field], job[field .. "_name"] = reference, name
  return reference
end

local function generated_reference(job, chunk)
  local reference = ensure_reference(job)
  if not reference.is_chunk_generated(chunk) then
    reference.request_to_generate_chunks({ x = chunk.x * 32 + 16, y = chunk.y * 32 + 16 }, 0)
    reference.force_generate_chunk_requests()
  end
  hide_reference(reference)
  if not job.surface.valid then
    job.failed = job.failed + 1
    log("Regenerate Chunk Tool: source surface disappeared during reference generation")
    return
  end
  return reference
end

local function capture_water_occlusion(job, chunk, snapshot)
  local reference = generated_reference(job, chunk)
  if not reference then return end
  snapshot.water_positions, snapshot.native_water_resources = {}, {}
  for _, position in ipairs(snapshot.landfill_positions) do
    if reference.get_tile(position).collides_with("water_tile") then
      snapshot.water_positions[chunk_key(position)] = true
    end
  end
  for _, resource in pairs(reference.find_entities_filtered({ area = M.area(chunk), type = "resource", force = "neutral" })) do
    if inside(resource.position, chunk) then
      snapshot.native_water_resources[resource_key(resource.name, resource.position)] = true
    end
  end
  for key, resource in pairs(snapshot.resources) do
    if water_occludes_resource(snapshot, resource.name, resource.position) then snapshot.resources[key] = nil end
  end
end

local function capture_scorch_terrain(job, chunk, snapshot)
  local reference = generated_reference(job, chunk)
  if not reference then return end
  for _, saved in ipairs(snapshot.tiles) do
    local tile = reference.get_tile(saved.position)
    saved.natural = { name = tile.name, hidden = tile.hidden_tile, double_hidden = tile.double_hidden_tile }
    saved.natural_water = tile.collides_with("water_tile")
  end
end

local function capture_exhausted_resources(job, chunk, snapshot)
  local reference = generated_reference(job, chunk)
  if not reference then return end
  local snapshots = { [chunk_key(chunk)] = snapshot }
  for _, resource in pairs(reference.find_entities_filtered({ area = M.area(chunk), type = "resource", force = "neutral" })) do
    if inside(resource.position, chunk) and ((job.options.preserve and beneath_player_entity(job.surface, resource))
      or (job.options.preserve_tiles and overlaps_preserved_tiles(job.surface, resource, snapshots))) then
      local key = resource_key(resource.name, resource.position)
      if not snapshot.resources[key]
        and #job.surface.find_entities_filtered({ type = "resource", position = resource.position, radius = 0.01 }) == 0 then
        snapshot.resources[key] = {
          name = resource.name,
          position = resource.position,
          amount = resource.amount,
          initial_amount = resource.initial_amount
        }
      end
    end
  end
end

local function clear_reference_chunks(job)
  for _, field in ipairs({ "reference", "cliff_reference" }) do
    local reference = job[field]
    if reference and reference.valid and not reference_occupied(reference) then
      for chunk in reference.get_chunks() do
        if reference.is_chunk_generated(chunk) then reference.delete_chunk(chunk) end
      end
    end
  end
end

local function finish_job(job)
  if not job.creep_finished and job.creep_chunks and #job.creep_chunks > 0 and job.surface.valid then
    job.phase, job.creep_index = "creep", 1
    return job
  end
  if job.phase ~= "cleanup" then
    local pending, failures = {}, {}
    for _, field in ipairs({ "reference", "cliff_reference" }) do
      local reference = job[field]
      if reference and reference.valid then
        if not reference_occupied(reference) and game.delete_surface(reference) then
          pending[#pending + 1] = reference
        else
          job.failed = job.failed + 1
          failures[#failures + 1] = reference.name
          for _, force in pairs(game.forces) do force.set_surface_hidden(reference, false) end
          log("Regenerate Chunk Tool: could not safely remove temporary reference surface " .. reference.name)
        end
      end
    end
    if #failures > 0 then job.cleanup_failure = table.concat(failures, ", ") end
    if #pending > 0 then
      job.cleanup_surfaces, job.phase = pending, "cleanup"
      return job
    end
  end
  job.done = true
  storage.job = nil
  return job
end

local function filter_entities(surface, chunk, options, clear_for_regeneration, snapshots, creep, scorched)
  local success = true
  for _, entity in pairs(surface.find_entities_filtered({ area = M.area(chunk) })) do
    if entity.valid and inside(entity.position, chunk) and natural_entity(entity) then
      local category = M.category(entity.prototype, entity.force.name)
      local snapshot = snapshots and snapshots[position_key(entity.position)]
      local water_occluded = category == "resources" and water_occludes_resource(snapshot, entity.name, entity.position)
      local preserve_resource = category == "resources" and options.resources
        and not water_occluded
        and ((snapshot and snapshot.resources and snapshot.resources[resource_key(entity.name, entity.position)])
          or (options.preserve and (not snapshot or not snapshot.resources) and beneath_player_entity(surface, entity)))
      -- Preserve only deposits recorded before regeneration, not newly generated resources on paving.
      if category and not preserve_resource and (water_occluded or not options[category]
        or (clear_for_regeneration and entity.prototype.autoplace_specification)
        or (options.preserve_tiles and overlaps_preserved_tiles(surface, entity, snapshots))
        or ((category == "rocks" or category == "trees") and overlaps_player_building(surface, entity.bounding_box, false))) then
        if not entity.destroy({ do_cliff_correction = entity.type == "cliff" }) then
          success = false
          log("Regenerate Chunk Tool: could not remove " .. entity.name .. " at " .. chunk.x .. "," .. chunk.y)
        end
      end
    end
  end
  for _, decorative in pairs(surface.find_decoratives_filtered({ area = M.area(chunk) })) do
    if inside(decorative.position, chunk) and (not options.decoratives or clear_for_regeneration
      or (options.preserve_tiles and preserved_position(surface, decorative.position, snapshots))
      or overlaps_player_building(surface, decorative_area(decorative), decorative.decorative.grows_through_rail_path)) then
      surface.destroy_decoratives({ position = decorative.position, name = decorative.decorative.name })
    end
  end
  restore_decoratives(surface, chunk, options.preserve_creep, creep, creep_names)
  local restored = scorch.restore(surface, M.area(chunk), scorched, options.preserve_scorch, player_tile, options.preserve)
  restore_decoratives(surface, chunk, options.preserve_scorch, scorched and scorched.decoratives, scorch.decorative_names)
  return success and restored
end

local function track_chunks(job)
  job.tile_snapshots = job.tile_snapshots or {}
  if job.active_chunks then return end
  job.active_chunks, job.queued_chunks, job.spawned_units = {}, {}, {}
  for _, chunk in ipairs(job.batch) do job.active_chunks[chunk_key(chunk)] = true end
  for index = job.index, #job.chunks do job.queued_chunks[chunk_key(job.chunks[index])] = true end
end

local function remove_spawned_unit(job, entity)
  if entity.valid and entity.force.name == "enemy" and entity.type ~= "character" and not entity.destroy() then
    job.failed = job.failed + 1
    log("Regenerate Chunk Tool: could not remove a creature spawned by a reset nest")
  end
end

function M.on_chunk_generated(event)
  local job = storage.job
  if not job or not job.surface.valid or event.surface ~= job.surface then return end
  track_chunks(job)
  if job.active_chunks[chunk_key(event.position)] then
    local snapshot = job.tile_snapshots[chunk_key(event.position)]
    restore_player_tiles(event.surface, snapshot)
    local restored = restore_resources(event.surface, snapshot)
    local filtered = filter_entities(event.surface, event.position, job.options, false, job.tile_snapshots,
      job.creep_snapshots and job.creep_snapshots[chunk_key(event.position)],
      job.scorch_snapshots and job.scorch_snapshots[chunk_key(event.position)])
    if not restored or not filtered then
      job.failed = job.failed + 1
    end
  end
end

function M.on_entity_spawned(event)
  local job = storage.job
  local entity, spawner = event.entity, event.spawner
  if not job or not entity.valid or entity.force.name ~= "enemy"
    or entity.type == "character" or entity.surface ~= job.surface then
    return
  end
  track_chunks(job)
  if job.options.preserve_tiles and job.active_chunks[position_key(entity.position)]
    and overlaps_preserved_tiles(job.surface, entity, job.tile_snapshots) then
    remove_spawned_unit(job, entity)
    return
  end
  if job.options.enemies then return end
  -- Creatures can cross chunk edges; queued-source cleanup waits for that chunk's protection check.
  if spawner.valid and spawner.surface == job.surface then
    local key = position_key(spawner.position)
    if job.active_chunks[key] or job.active_chunks[position_key(entity.position)] then
      remove_spawned_unit(job, entity)
    elseif job.queued_chunks[key] then
      local units = job.spawned_units[key] or {}
      units[#units + 1] = entity
      job.spawned_units[key] = units
    end
  elseif not spawner.valid and job.active_chunks[position_key(entity.position)] then
    remove_spawned_unit(job, entity)
  end
end

function M.start(plan, player)
  if storage.job then return false end
  local creep_snapshots, scorch_snapshots = {}, {}
  -- Capture the whole selection before generated nests can spill creep into later batches.
  for _, chunk in ipairs(plan.chunks) do
    creep_snapshots[chunk_key(chunk)] = plan.options.preserve_creep and capture_decoratives(plan.surface, chunk, creep_names) or {}
    local snapshot = scorch.capture(plan.surface, M.area(chunk))
    snapshot.decoratives = plan.options.preserve_scorch and capture_decoratives(plan.surface, chunk, scorch.decorative_names) or {}
    scorch_snapshots[chunk_key(chunk)] = snapshot
  end
  storage.job = {
    surface = plan.surface,
    chunks = plan.chunks,
    selected = plan.selected,
    options = plan.options,
    player_index = player.index,
    force = player.force,
    index = 1,
    completed = 0,
    skipped = plan.skipped.players + plan.skipped.structures + plan.skipped.ungenerated,
    skipped_players = plan.skipped.players,
    failed = 0,
    cliffs_restored = 0,
    cliffs_skipped = 0,
    cliff_skipped_chunks = 0,
    creep_snapshots = creep_snapshots,
    scorch_snapshots = scorch_snapshots,
    creep_chunks = {},
    batch = {},
    phase = "select"
  }
  track_chunks(storage.job)
  return true
end

function M.advance()
  local job = storage.job
  if not job then return end
  if job.phase == "cleanup" then
    for _, reference in ipairs(job.cleanup_surfaces or { job.reference }) do
      if reference.valid then return job end
    end
    return finish_job(job)
  end
  if not job.surface.valid then
    job.failed = job.failed + #job.chunks - job.index + 1 + #job.batch
    return finish_job(job)
  end
  local surface = job.surface
  track_chunks(job)
  if job.phase == "creep" then
    local last = math.min(#job.creep_chunks, job.creep_index + BATCH_SIZE - 1)
    for index = job.creep_index, last do
      local chunk = job.creep_chunks[index]
      if surface.is_chunk_generated(chunk) then
        restore_decoratives(surface, chunk, job.options.preserve_creep, job.creep_snapshots[chunk_key(chunk)], creep_names)
        local scorched = job.scorch_snapshots and job.scorch_snapshots[chunk_key(chunk)]
        if not scorch.restore(surface, M.area(chunk), scorched, job.options.preserve_scorch, player_tile, job.options.preserve)
          and not chunk.failed then
          job.failed = job.failed + 1
          chunk.failed = true
        end
        restore_decoratives(surface, chunk, job.options.preserve_scorch, scorched and scorched.decoratives, scorch.decorative_names)
        if job.force.valid then job.force.chart(surface, M.area(chunk)) end
      else
        job.failed = job.failed + 1
        log("Regenerate Chunk Tool: could not restore creep in ungenerated chunk " .. chunk_key(chunk))
      end
    end
    job.creep_index = last + 1
    if job.creep_index <= #job.creep_chunks then return job end
    job.creep_finished = true
    return finish_job(job)
  end
  if job.phase == "generate" then
    for _, chunk in ipairs(job.batch) do
      if surface.is_chunk_generated(chunk) then
        job.failed = job.failed + 1
        chunk.failed = true
        log("Regenerate Chunk Tool: chunk deletion did not complete at " .. chunk.x .. "," .. chunk.y)
      else
        surface.request_to_generate_chunks({ chunk.x * 32 + 16, chunk.y * 32 + 16 }, 0)
      end
    end
    surface.force_generate_chunk_requests()
    job.phase = "finish"
    return job
  elseif job.phase == "finish" then
    for _, chunk in ipairs(job.batch) do
      if not chunk.failed and surface.is_chunk_generated(chunk) then
        local snapshot = job.tile_snapshots[chunk_key(chunk)]
        restore_player_tiles(surface, snapshot)
        local restored = restore_resources(surface, snapshot)
        local filtered = filter_entities(surface, chunk, job.options, false, job.tile_snapshots,
          job.creep_snapshots and job.creep_snapshots[chunk_key(chunk)],
          job.scorch_snapshots and job.scorch_snapshots[chunk_key(chunk)])
        local refilled = not job.options.refill or refill_resources(surface, snapshot)
        -- Regenerated resources do not automatically reconnect preserved mining drills.
        for _, drill in pairs(surface.find_entities_filtered({ area = M.area(chunk), type = "mining-drill" })) do
          drill.update_connections()
        end
        if job.force.valid then job.force.chart(surface, M.area(chunk)) end
        if restored and filtered and refilled then
          job.completed = job.completed + 1
        else
          job.failed = job.failed + 1
          chunk.failed = true
        end
      elseif not chunk.failed then
        job.failed = job.failed + 1
        log("Regenerate Chunk Tool: chunk regeneration failed at " .. chunk.x .. "," .. chunk.y)
      end
      job.tile_snapshots[chunk_key(chunk)] = nil
    end
    job.batch = {}
    job.phase = "select"
  end

  local player = game.get_player(job.player_index)
  local group = player and (player.permission_group or game.permissions.get_group(0))
  if not player or (game.is_multiplayer() and not player.admin)
    or not group.allows_action(defines.input_action.select_area) then
    job.skipped = job.skipped + #job.chunks - job.index + 1
    job.index = #job.chunks + 1
  end
  local catalog, decorative_names
  while job.index <= #job.chunks and #job.batch < BATCH_SIZE do
    local chunk = job.chunks[job.index]
    local key = chunk_key(chunk)
    local scorched = job.scorch_snapshots and job.scorch_snapshots[key]
    local clear_scorch = job.options.preserve_scorch == false and scorched and #scorched.tiles > 0
    job.index = job.index + 1
    local protected = not surface.is_chunk_generated(chunk) or M.protection(surface, chunk, job.options)
    if not protected and (job.options.preserve or job.options.preserve_tiles or clear_scorch) then
      local snapshot = (job.options.preserve or job.options.preserve_tiles) and capture_preservation(surface, chunk, job.options)
        or { tiles = {}, positions = {}, resources = {} }
      job.tile_snapshots[key] = snapshot
      local restore_cliffs = job.options.preserve and job.options.cliffs and cliffs.enabled(surface)
      local check_water = snapshot.landfill_positions and #snapshot.landfill_positions > 0
      if job.options.refill or restore_cliffs or check_water or clear_scorch then
        if clear_scorch then capture_scorch_terrain(job, chunk, scorched) end
        if check_water then capture_water_occlusion(job, chunk, snapshot) end
        if job.options.refill and surface.valid then capture_exhausted_resources(job, chunk, snapshot) end
        if restore_cliffs and surface.valid then
          cliffs.generate(ensure_reference(job), ensure_reference(job, true), chunk)
          hide_reference(job.reference)
          hide_reference(job.cliff_reference)
        end
        if not surface.valid then
          job.failed = job.failed + #job.chunks - job.index + 1 + #job.batch
          clear_reference_chunks(job)
          return finish_job(job)
        end
        protected = not surface.valid or not surface.is_chunk_generated(chunk) or M.protection(surface, chunk, job.options)
      end
    end
    if protected then
      job.skipped = job.skipped + 1
      if protected == "players" then job.skipped_players = (job.skipped_players or 0) + 1 end
      job.queued_chunks[key], job.spawned_units[key] = nil, nil
      job.tile_snapshots[key] = nil
    else
      job.active_chunks[key] = true
      if job.creep_chunks then job.creep_chunks[#job.creep_chunks + 1] = chunk end
      job.queued_chunks[key] = nil
      for _, unit in ipairs(job.spawned_units[key] or {}) do remove_spawned_unit(job, unit) end
      job.spawned_units[key] = nil
      if job.options.preserve then
        local restored = restore_resources(surface, job.tile_snapshots[key])
        local filtered = filter_entities(surface, chunk, job.options, true, job.tile_snapshots,
          job.creep_snapshots and job.creep_snapshots[key], scorched)
        if restored and filtered and job.options.cliffs and cliffs.enabled(surface) then
          local skipped, count, reason
          if reference_occupied(job.reference) or reference_occupied(job.cliff_reference) then
            count, skipped, reason = 0, 0, "occupied-reference"
          else
            filtered, count, skipped, reason = cliffs.restore(surface, job.reference, job.cliff_reference,
              chunk, job.options.preserve_tiles, player_tile)
          end
          job.cliffs_restored = (job.cliffs_restored or 0) + count
          job.cliffs_skipped = (job.cliffs_skipped or 0) + skipped
          if reason then
            job.cliff_skipped_chunks = (job.cliff_skipped_chunks or 0) + 1
            log("Regenerate Chunk Tool: skipped cliff restoration at " .. key .. ": " .. reason)
          end
        end
        if restored and filtered then
          catalog = catalog or M.catalog(surface)
          local names = {}
          for _, category in ipairs(M.categories) do
            if job.options[category] then
              for _, name in ipairs(catalog[category]) do names[#names + 1] = name end
            end
          end
          if #names > 0 then surface.regenerate_entity(names, { chunk }) end
          if job.options.decoratives then
            if not decorative_names then
              decorative_names = {}
              for name, prototype in pairs(prototypes.decorative) do
                if prototype.autoplace_specification and not creep_types[name] and name ~= "nuclear-ground-patch" then
                  decorative_names[#decorative_names + 1] = name
                end
              end
              table.sort(decorative_names)
            end
            if #decorative_names > 0 then surface.regenerate_decorative(decorative_names, { chunk }) end
          end
          job.batch[#job.batch + 1] = chunk
        else
          job.failed = job.failed + 1
          chunk.failed = true
          if job.force.valid then job.force.chart(surface, M.area(chunk)) end
          job.tile_snapshots[key] = nil
        end
      else
        surface.delete_chunk(chunk)
        job.batch[#job.batch + 1] = chunk
      end
    end
  end
  clear_reference_chunks(job)
  if #job.batch > 0 then
    job.phase = job.options.preserve and "finish" or "generate"
  else
    return finish_job(job)
  end
  return job
end

return M
