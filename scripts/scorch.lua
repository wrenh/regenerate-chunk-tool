local M = {}
M.entity_names = { "huge-scorchmark", "huge-scorchmark-tintable" }
M.decorative_names = { "nuclear-ground-patch" }
local GROUND = "nuclear-ground"

local function inside(position, area)
  return position.x >= area.left_top.x and position.x < area.right_bottom.x
    and position.y >= area.left_top.y and position.y < area.right_bottom.y
end

local function position_key(position)
  return position.x .. "," .. position.y
end

function M.is_entity(name)
  return name == "huge-scorchmark" or name == "huge-scorchmark-tintable"
end

function M.capture(surface, area)
  local snapshot = { tiles = {}, entities = {} }
  for _, tile in pairs(surface.find_tiles_filtered({ area = area })) do
    if inside(tile.position, area) and (tile.name == GROUND or tile.hidden_tile == GROUND or tile.double_hidden_tile == GROUND) then
      snapshot.tiles[#snapshot.tiles + 1] = {
        position = tile.position, name = tile.name, hidden = tile.hidden_tile, double_hidden = tile.double_hidden_tile
      }
    end
  end
  for _, entity in pairs(surface.find_entities_filtered({ area = area, name = M.entity_names })) do
    if inside(entity.position, area) then
      snapshot.entities[#snapshot.entities + 1] = {
        entity = entity, name = entity.name, position = entity.position, force = entity.force.name,
        orientation = entity.orientation, variation = entity.graphics_variation, color = entity.color,
        expires = entity.type == "corpse" and entity.corpse_expires
      }
    end
  end
  return snapshot
end

local function protected_water(surface, position)
  for _, entity in pairs(surface.find_entities_filtered({
    area = { position, { x = position.x + 1, y = position.y + 1 } }
  })) do
    if entity.force.name ~= "neutral" and entity.force.name ~= "enemy" then return true end
  end
  return false
end

local function restore_tile(surface, saved, keep, is_player_tile, preserve)
  local tile = surface.get_tile(saved.position)
  local target = { name = tile.name, position = saved.position, hidden = tile.hidden_tile, double_hidden = tile.double_hidden_tile }
  if keep then
    if saved.name == GROUND then
      if preserve and is_player_tile({ name = tile.name }) then return true end
      target.name, target.hidden, target.double_hidden = saved.name, saved.hidden, saved.double_hidden
    elseif tile.name == saved.name then
      if saved.hidden == GROUND then target.hidden = GROUND end
      if saved.double_hidden == GROUND then target.double_hidden = GROUND end
    end
  elseif tile.name == GROUND or tile.hidden_tile == GROUND or tile.double_hidden_tile == GROUND then
    local natural = saved.natural
    if not natural or natural.name == GROUND then
      log("Regenerate Chunk Tool: no natural terrain for nuclear scorch tile at " .. position_key(saved.position))
      return false
    end
    if tile.name == GROUND then
      if preserve and is_player_tile({ name = tile.hidden_tile }) then
        target.name, target.hidden, target.double_hidden = tile.hidden_tile, tile.double_hidden_tile, nil
      elseif preserve and saved.natural_water and protected_water(surface, saved.position) then
        log("Regenerate Chunk Tool: cannot replace nuclear scorch ground with water under a player entity at "
          .. position_key(saved.position))
        return false
      else
        target.name = natural.name
      end
    end
    if target.hidden == GROUND then target.hidden = natural.name end
    if target.double_hidden == GROUND then target.double_hidden = natural.hidden end
  end
  if tile.name ~= target.name then surface.set_tiles({ { name = target.name, position = target.position } }, false, false, false) end
  if surface.get_tile(saved.position).hidden_tile ~= target.hidden then surface.set_hidden_tile(saved.position, target.hidden) end
  if surface.get_tile(saved.position).double_hidden_tile ~= target.double_hidden then
    surface.set_double_hidden_tile(saved.position, target.double_hidden)
  end
  return true
end

function M.restore(surface, area, snapshot, keep, is_player_tile, preserve)
  if not snapshot then return true end
  local success = true
  for _, saved in ipairs(snapshot.tiles) do
    if not restore_tile(surface, saved, keep, is_player_tile, preserve) then success = false end
  end
  for _, entity in pairs(surface.find_entities_filtered({ area = area, name = M.entity_names })) do
    local retained = false
    if keep then
      for _, saved in ipairs(snapshot.entities) do
        if saved.entity.valid and saved.entity == entity then retained = true; break end
      end
    end
    if inside(entity.position, area) and not retained and not entity.destroy() then
      success = false
      log("Regenerate Chunk Tool: could not remove nuclear scorch mark at " .. position_key(entity.position))
    end
  end
  if keep then
    for _, saved in ipairs(snapshot.entities) do
      if not saved.entity.valid then
        local entity = surface.create_entity({ name = saved.name, position = saved.position, force = saved.force,
          enable_tree_removal = false, enable_cliff_removal = false })
        if not entity then
          success = false
          log("Regenerate Chunk Tool: could not restore nuclear scorch mark at " .. position_key(saved.position))
        else
          saved.entity = entity
          entity.orientation = saved.orientation
          if saved.variation then entity.graphics_variation = saved.variation end
          if saved.color then entity.color = saved.color end
          if entity.type == "corpse" then entity.corpse_expires = saved.expires end
        end
      end
    end
  end
  return success
end

return M
