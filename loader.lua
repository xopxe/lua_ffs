local M = {}

local vec3 = require 'fsim.vec3'
local inertia = require 'fsim.inertia'
local rbody = require 'fsim.rigid_body'

-- a fresh copy of a module, instead of the one require() shares: each world
-- gets its own fsim.world and fsim.medium, so it inherits nothing from others
local function new_instance(name)
  local filename = assert(package.searchpath(name, package.path))
  return assert(loadfile(filename))()
end

local function clone_table(def, skipset)
  local p = {}
  for k, v in pairs(def) do
    if not (skipset and skipset[k]) then
      p[k] = v
    end
  end
  return p
end

-- a fluid force names its medium, 'atmosphere' or 'ocean' (see fsim.fluid):
-- that fluid of the world's medium replaces the name
local function set_fluid(params, medium)
  if params.medium == nil then return end
  local fluid = medium[params.medium]
  assert(type(fluid) == 'table' and fluid.depth, 'unknown medium: ' .. tostring(params.medium))
  params.medium = fluid
end

local function parse_path(s)
  local p = {}
  for w in string.gmatch(s, "([^%.]+)") do
    p[#p + 1] = w
  end
  return p
end

-- builds the world defined by wrld into world, an fsim.world instance with
-- an fsim.medium instance as world.medium (fresh ones when not given)
M.parse_loadworld = function(wrld, world)
  world = world or new_instance('fsim.world')
  world.medium = world.medium or new_instance('fsim.medium')
  local medium = world.medium

  if wrld.randomseed then
    print('randomseed:', wrld.randomseed)
    math.randomseed(wrld.randomseed)
  end

  -- names the loader puts in the sandbox: they stay there for the world
  -- file's functions (write, close...), but are not copied into the world
  local skipset = { IMPORT_BODY = true, BODY_FROM_NAME = true, V3 = true, L = true, print = true, WORLD = true }

  -- link names if available
  for i = 1, #wrld.bodies do
    local name = wrld.bodies[i].name
    if name then
      assert(not wrld.bodies[name], 'duplicated name: ' .. tostring(name))
      wrld.bodies[name] = wrld.bodies[i]
    end
  end

  for fidx, fdef in ipairs(wrld.forces or {}) do
    local class = fdef.class
    local params = fdef.params
    local name = params.name
    print('world force class', class, 'under name', name)

    set_fluid(params, medium)

    local path = parse_path(fdef.class)
    local current = assert(require('fsim.' .. path[1]))
    for i = 2, #path - 1 do
      current = current[path[i]]
    end
    local f = current[path[#path]](params)
    wrld.forces[fidx] = f
    if name then
      assert(not wrld.forces[name], 'duplicated name: ' .. tostring(name))
      wrld.forces[name] = f
    end
  end

  do
    wrld.medium = wrld.medium or {}

    --surface
    local surface = wrld.medium.surface or { generator = 'flat', params = { h0 = 0 } }
    --[[
    local surface_generator = surface.generator
    local surface_params = surface.params
    medium.surface = require'fsim.surface'[surface_generator](surface_params)
    --]]
    medium.surface = require 'fsim.surface'.wavetrain_generate(surface.generator, surface.params)

    --atmosphere
    for k, v in pairs(wrld.medium.atmosphere or {}) do
      medium.atmosphere[k] = v
    end

    --ocean
    for k, v in pairs(wrld.medium.ocean or {}) do
      medium.ocean[k] = v
    end

    wrld.medium = medium
  end


  --wrld = world.new ( wrld )
  for k, v in pairs(wrld) do
    if not skipset[k] then
      if world[k] ~= nil and world[k] ~= v then print('Overwriting world.' .. k) end
      world[k] = v
    end
  end


  --return wrld
  return world
end

-- medium: the medium of the world the body is in, whose fluids its forces name
M.parse_loadbody = function(bdy, medium)
  local inertia_element
  local forces

  do
    local inertia_elements = {}
    for iidx, idef in ipairs(bdy.inertia or {}) do
      local class = idef.class
      local params = idef.params
      local name = params.name

      local e = inertia.element.from_shape(class, params)
      inertia_elements[iidx] = e
      if name then
        assert(not inertia_elements[name], 'duplicated name: ' .. tostring(name))
        inertia_elements[name] = e
      end
    end
    if #inertia_elements == 1 then
      inertia_element = inertia_elements[1]
    else
      inertia_element = inertia.element.from_elements(inertia_elements)
    end
  end

  do
    bdy.inertia = assert(inertia_element)
    forces = bdy.forces or {} --store forces away for setting them after body creadion
    bdy.forces = nil
    bdy = rbody.new(bdy)
  end

  do
    for fidx, fdef in ipairs(forces) do
      local class = fdef.class
      local params = fdef.params
      local name = params.name

      params.body = bdy --!!!!!!!! implies one&only one exists
      set_fluid(params, medium)

      local path = parse_path(fdef.class)
      local current = assert(require('fsim.' .. path[1]))
      for i = 2, #path - 1 do
        current = current[path[i]]
      end
      local f = current[path[#path]](params)
      forces[fidx] = f
      if name then
        assert(not forces[name], 'duplicated name: ' .. tostring(name))
        forces[name] = f
      end
    end
    bdy.forces = forces
  end

  return bdy
end


local create_vector = function(v)
  return vec3.new(v)
end

-- name_store: the bodies of the world being loaded, by name
local import_body = function(filename, params, medium, name_store)
  local loadobject = { V3 = create_vector }
  local name = assert(params and params.name, 'IMPORT_BODY needs a name: ' .. tostring(filename))
  print("importing body from", filename, 'as', name)
  local cmd = assert(loadfile(filename, 'bt', loadobject))
  cmd()
  -- overwrite fields from file object
  for k, v in pairs(params) do
    loadobject[k] = v
  end
  local b = M.parse_loadbody(loadobject, medium)
  assert(not name_store[name], 'duplicated name: ' .. tostring(name))
  name_store[name] = b
  return b
end

M.load_world = function(filename)
  -- this world's own instances, created before running the file, as
  -- building its bodies needs the medium
  local world = new_instance('fsim.world')
  world.medium = new_instance('fsim.medium')
  -- this world's bodies by name, for BODY_FROM_NAME while loading and later
  -- (from the world's write(), close()...), whatever worlds load meanwhile
  local name_store = {}
  local loadobject = {
    IMPORT_BODY = function(filename, params)
      return import_body(filename, params, world.medium, name_store)
    end,
    BODY_FROM_NAME = function(name)
      return assert(name_store[name], 'unknown name: ' .. tostring(name))
    end,
    V3 = create_vector,
    L = assert(_G),
    print = print,
    WORLD = world, -- live world state, e.g. WORLD.now
  }              -- check skipset above
  print("loading world from", filename)
  local cmd = assert(loadfile(filename, 'bt', loadobject))
  cmd()
  local w = M.parse_loadworld(loadobject, world)
  return w
end

return M
