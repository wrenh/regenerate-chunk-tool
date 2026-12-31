local M = {}

local function inside(position, area)
  return position.x >= area.left_top.x and position.x < area.right_bottom.x
    and position.y >= area.left_top.y and position.y < area.right_bottom.y
end

local function key(position)
  return position.x .. "," .. position.y
end

local function area(chunk, padding)
  return { left_top = { x = chunk.x * 32 - padding, y = chunk.y * 32 - padding },
    right_bottom = { x = (chunk.x + 1) * 32 + padding, y = (chunk.y + 1) * 32 + padding } }
end

local function snapshot(surface, bounds)
  local result = {}
  for _, entity in pairs(surface.find_entities_filtered({ area = bounds, type = "cliff" })) do
    if inside(entity.position, bounds) then
      result[key(entity.position)] = { name = entity.name, position = entity.position,
        orientation = entity.cliff_orientation, entity = entity }
    end
  end
  return result
end

local function create(surface, saved)
  local entity = surface.create_entity({ name = saved.name, position = saved.position,
    cliff_orientation = saved.orientation, force = "neutral", enable_tree_removal = false, enable_cliff_removal = false })
  if not entity then
    log("Regenerate Chunk Tool: could not recreate cliff at " .. key(saved.position))
  end
  return entity
end

function M.enabled(surface)
  local settings = surface.map_gen_settings.cliff_settings
  return not surface.generate_with_lab_tiles and settings and settings.name and settings.name ~= ""
    and settings.cliff_elevation_interval ~= 0 and settings.richness ~= 0
end

function M.generate(reference, workspace, chunk)
  local position = { x = chunk.x * 32 + 16, y = chunk.y * 32 + 16 }
  reference.request_to_generate_chunks(position, 1)
  reference.force_generate_chunk_requests()
  workspace.request_to_generate_chunks(position, 1)
  workspace.force_generate_chunk_requests()
end

function M.overlaps_tiles(surface, entity, is_player_tile)
  local box = entity.bounding_box
  local x = (box.left_top.x + box.right_bottom.x) / 2
  local y = (box.left_top.y + box.right_bottom.y) / 2
  -- BoundingBox may be rotated. Its enclosing circle bounds every orientation.
  local radius = math.sqrt((box.right_bottom.x - box.left_top.x)^2 + (box.right_bottom.y - box.left_top.y)^2) / 2
  local bounds = { { x - radius, y - radius }, { x + radius, y + radius } }
  for _, tile in pairs(surface.find_tiles_filtered({ area = bounds })) do
    if is_player_tile(tile) then
      local position = tile.position
      for _, cliff in pairs(entity.surface.find_entities_filtered({
        area = { { position.x, position.y }, { position.x + 1, position.y + 1 } }, type = "cliff"
      })) do
        if cliff == entity then return true end
      end
    end
  end
  return false
end

local function protected(surface, workspace, entity, preserve_tiles, is_player_tile)
  for _, collider in pairs(surface.find_entities_filtered({ area = entity.bounding_box })) do
    if collider.type ~= "resource" and collider.type ~= "cliff" then return true end
  end
  for _, player in pairs(game.players) do
    if player.physical_surface == surface then
      for _, cliff in pairs(workspace.find_entities_filtered({ position = player.physical_position, type = "cliff" })) do
        if cliff == entity then return true end
      end
    end
  end
  return preserve_tiles and M.overlaps_tiles(surface, entity, is_player_tile)
end

local function rebuild(workspace, saved)
  for _, entity in pairs(workspace.find_entities_filtered({ type = "cliff" })) do
    if not entity.destroy({ do_cliff_correction = false }) then
      log("Regenerate Chunk Tool: could not clear temporary cliff")
      return false
    end
  end
  for _, cliff in pairs(saved) do if not create(workspace, cliff) then return false end end
  return true
end

function M.restore(surface, reference, workspace, chunk, preserve_tiles, is_player_tile)
  local target, context = area(chunk, 0), area(chunk, 32)
  local original, current = snapshot(reference, context), snapshot(surface, context)
  local total = 0
  for _, cliff in pairs(original) do if inside(cliff.position, target) then total = total + 1 end end
  if total == 0 then return true, 0, 0 end
  for position, cliff in pairs(current) do
    if not original[position] or original[position].name ~= cliff.name then
      return true, 0, total, "different-network"
    end
  end
  if not rebuild(workspace, original) then return false, 0, total end
  for position, cliff in pairs(snapshot(workspace, context)) do
    if not inside(cliff.position, target) and not current[position] and cliff.entity.valid then
      if not cliff.entity.destroy({ do_cliff_correction = true }) then
        log("Regenerate Chunk Tool: could not trim temporary cliff boundary")
        return false, 0, total
      end
    end
  end
  while true do
    local removed = 0
    for position, cliff in pairs(snapshot(workspace, target)) do
      if cliff.entity.valid and protected(surface, workspace, cliff.entity, preserve_tiles, is_player_tile) then
        if current[position] then return true, 0, total, "protected-existing-cliff" end
        if not cliff.entity.destroy({ do_cliff_correction = true }) then
          log("Regenerate Chunk Tool: could not trim temporary protected cliff")
          return false, 0, total
        end
        removed = removed + 1
      end
    end
    if removed == 0 then break end
  end
  local desired = snapshot(workspace, context)
  local additions, affected = {}, {}
  local retained = 0
  for position, cliff in pairs(desired) do
    if inside(cliff.position, target) then
      retained = retained + 1
      if not current[position] then additions[#additions + 1] = cliff end
    end
  end
  -- Let the engine identify exactly which neighboring end caps the new pieces change.
  for _, cliff in ipairs(additions) do
    if cliff.entity.valid and not cliff.entity.destroy({ do_cliff_correction = true }) then
      log("Regenerate Chunk Tool: could not evaluate temporary cliff end caps")
      return false, 0, total
    end
  end
  local without_additions = snapshot(workspace, context)
  for position, cliff in pairs(desired) do
    local before = without_additions[position]
    if not inside(cliff.position, target) and (not before or before.orientation ~= cliff.orientation) then
      affected[position] = true
    end
  end
  if not rebuild(workspace, desired) then return false, 0, total end
  desired = snapshot(workspace, context)
  local replacements, planned_additions = {}, {}
  for position, cliff in pairs(desired) do
    local existing = current[position]
    if inside(cliff.position, target) or affected[position] then
      if not existing or existing.orientation ~= cliff.orientation then
        if protected(surface, workspace, cliff.entity, preserve_tiles, is_player_tile) then
          return true, 0, total, "protected-boundary"
        end
        if existing then
          replacements[#replacements + 1] = { previous = existing.entity, desired = cliff }
        elseif inside(cliff.position, target) then
          planned_additions[#planned_additions + 1] = cliff
        end
      end
    end
  end
  for _, replacement in ipairs(replacements) do
    if not replacement.previous.valid or not replacement.previous.destroy({ do_cliff_correction = false }) then
      log("Regenerate Chunk Tool: could not replace a cliff end cap")
      return false, 0, total
    end
  end
  for _, replacement in ipairs(replacements) do
    if not create(surface, replacement.desired) then return false, 0, total end
  end
  for _, cliff in ipairs(planned_additions) do
    if not create(surface, cliff) then return false, 0, total end
  end
  return true, #planned_additions, total - retained
end

return M
