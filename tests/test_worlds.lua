-- Load the scenario files in world/ and run them headless.
-- No world.init() is called, so nothing is written to disk.
local T = require 'tests.lib'

local function load ( filename, keep_modules )
  if not keep_modules then T.reset_modules() end
  return T.quiet(require('loader').load_world, filename)
end

local function run ( w, seconds, dt )
  dt = dt or 0.005
  w.now = 0
  for _ = 1, math.floor(seconds / dt + 0.5) do
    w:step(dt)
  end
  for _, b in ipairs(w.bodies) do
    T.finite(b.position, tostring(b.name) .. ' position')
    T.finite(b.velocity, tostring(b.name) .. ' velocity')
  end
end

-- loads a world from source written to a temporary file
local function load_source ( source, keep_modules )
  local path = os.tmpname()
  local f = assert(io.open(path, 'w'))
  f:write(source)
  f:close()
  local ok, res = pcall(load, path, keep_modules)
  os.remove(path)
  if not ok then error(res, 0) end
  return res
end

T.test('sea: boat and buoy float', function()
  local w = load('world/sea.lua')
  T.eq(#w.bodies, 2)
  T.ok(w.bodies.boatb and w.bodies.buoy, 'bodies registered by name')
  run(w, 20)
  for _, b in ipairs(w.bodies) do
    -- the powsine sea surface (K = 2, sum(A) = 0.46) sits between about
    -- -0.34 and +0.57, around its mean level h0 = 0
    T.ok(b.position[3] > -1.0 and b.position[3] < 1.0, b.name .. ' z = ' .. b.position[3])
  end
end)

T.test('sea_flat: body without gravity stays put', function()
  local w = load('world/sea_flat.lua')
  run(w, 5)
  T.vnear(w.bodies.pair.position, {0, 0, 5})
end)

T.test('drop: tennis balls end up floating', function()
  local w = load('world/drop.lua')
  run(w, 30)
  for _, b in ipairs(w.bodies) do
    T.ok(b.position[3] > 0 and b.position[3] < 0.2, b.name .. ' z = ' .. b.position[3])
  end
end)

T.test('balloon: rises and drifts with the wind', function()
  local w = load('world/balloon.lua')
  run(w, 10)
  local b = w.bodies.b
  T.ok(b.position[3] > 10, 'rises: z = ' .. b.position[3])
  T.ok(b.position[1] > 0, 'drifts downwind: x = ' .. b.position[1])
end)

T.test('flight: glides', function()
  local w = load('world/flight.lua')
  run(w, 10)
  local a = w.bodies.avion
  T.ok(a.position[3] < 200 and a.position[3] > 100, 'z = ' .. a.position[3])
  T.ok(a.position[1] > 100, 'x = ' .. a.position[1])
end)

T.test('pendulum: anchor stays fixed, ball hangs from the spring', function()
  local w = load('world/pendulum.lua')
  T.ok(w.forces.spring1, 'spring registered by name')
  run(w, 10)
  T.vnear(w.bodies.b1.position, {0, 0, 2})
  T.ok(w.bodies.b2.position[3] < 2, 'ball below the anchor')
end)

-- data files ----------------------------------------------------------------

-- run a world's init/write/close as start.lua does, with files and
-- gnuplot stubbed out; returns the written rows and the commands run
local function capture_data ( filename )
  local w = load(filename)
  local rows, opened, ran = {}, {}, {}
  local real_open, real_execute = io.open, os.execute
  io.open = function ( path )
    opened[#opened+1] = path
    return { write = function ( _, s ) rows[#rows+1] = s end, close = function () end }
  end
  os.execute = function ( cmd ) ran[#ran+1] = cmd end
  local ok, err = pcall(function()
    if w.init then T.quiet(w.init) end
    w.now = 0
    for i = 1, 1000 do
      w:step(0.005)
      if i % 200 == 0 and w.write then w.write() end  -- once per simulated second
    end
    if w.close then w.close() end
  end)
  io.open, os.execute = real_open, real_execute
  if not ok then error(err, 0) end
  return rows, opened, ran
end

for _, case in ipairs{
  {'world/drop.lua', 'drop.data'},
  {'world/balloon.lua', 'balloon.data'},
  {'world/flight.lua', 'wing.data'},
  {'world/pendulum.lua', 'pendulum.data'},
} do
  local world_file, data_file = case[1], case[2]
  T.test(world_file .. ': writes ' .. data_file, function()
    local rows, opened, ran = capture_data(world_file)
    T.eq(opened[1], data_file)
    T.eq(#rows, 5)
    for k, row in ipairs(rows) do
      local cols = {}
      for x in row:gmatch('%S+') do cols[#cols+1] = tonumber(x) end
      T.eq(#cols, 6, 'numeric columns in ' .. row)
      T.near(cols[1], k, 1e-6, 'first column is the time')
    end
    T.ok(ran[1] and ran[1]:find('gnuplot'), 'close() plots the data')
  end)
end

T.test('loader keeps its sandbox names out of the world', function()
  local w = load('world/balloon.lua')
  for _, k in ipairs{'IMPORT_BODY', 'BODY_FROM_NAME', 'DATA_FILE', 'V3', 'L', 'print', 'WORLD'} do
    T.ok(rawget(w, k) == nil, 'world.' .. k)
  end
end)

T.test('worlds without a data file write nothing', function()
  for _, f in ipairs{'world/sea.lua', 'world/sea_flat.lua'} do
    local rows, opened = capture_data(f)
    T.eq(#rows, 0, f)
    T.eq(#opened, 0, f)
  end
end)

T.test('flight: in the sea the plane sinks at its fuselage\'s terminal speed', function()
  -- the glide ends in the sea at ~20 s, where only the fuselage's water drag
  -- acts (the wings are air-only): it sinks nose first, at the speed where
  -- that drag, aligned (Cd 0.1, 0.5 x 0.5 m), holds its 100 kg
  local v_t = math.sqrt(100 * 9.8 / (0.5 * 1025 * 0.1 * 0.5^2))
  for _, dt in ipairs{0.005, 0.001} do
    local w = load('world/flight.lua')
    run(w, 35, dt)
    local a = w.bodies.avion
    T.ok(a.position[3] < 0, 'in the water, z = ' .. a.position[3])
    T.rnear(a.velocity:norm(), v_t, 1e-3, 'dt = ' .. dt)
    T.rnear(-a.velocity[3], v_t, 1e-3, 'straight down')
  end
end)

T.test('a world does not inherit the previous one\'s medium', function()
  load('world/balloon.lua')                 -- sets a 0.5 m/s wind
  local w = load('world/drop.lua', true)    -- no wind
  T.vnear(w.medium.atmosphere.current, {0, 0, 0})
end)

T.test('a world does not inherit the previous one\'s fields', function()
  load('world/pendulum.lua')                -- a world force, camera, box colours
  local w = load_source([[
bodies = { IMPORT_BODY('objects/avion.lua', { name = 'avion', position = V3{0, 0, 200} }) }
]], true)                                   -- none of them
  T.eq(#w.forces, 0, 'world forces')
  T.eq(w.forces.spring1, nil, 'named world force')
  T.eq(w.camera, nil, 'camera')
  T.eq(w.inertia_bbox_color, nil, 'inertia_bbox_color')
  T.eq(w.now, 0, 'now')
  T.ok(w.bodies.avion and #w.bodies == 1, 'only its own bodies')
  run(w, 1)
end)

T.test('worlds loaded together keep their own world and medium', function()
  local w1 = load('world/balloon.lua')      -- 0.5 m/s wind, flat sea
  local w2 = load('world/sea.lua', true)    -- no wind, powsine waves
  T.ok(w1 ~= w2 and w1.medium ~= w2.medium, 'separate instances')
  T.vnear(w1.medium.atmosphere.current, {0.5, 0, 0}, 1e-9, 'balloon wind')
  T.vnear(w2.medium.atmosphere.current, {0, 0, 0}, 1e-9, 'sea wind')
  T.eq(w1.medium.surface.generator, 'flat')
  T.eq(w2.medium.surface.generator, 'powsine_wave')
  for _, w in ipairs{w1, w2} do
    for _, b in ipairs(w.bodies) do
      for _, f in ipairs(b.forces) do
        T.ok(f.medium == w.medium.atmosphere or f.medium == w.medium.ocean,
          b.name .. ' force uses a fluid of its world\'s medium')
      end
    end
  end
  run(w1, 10)                               -- the balloon drifts with its wind
  T.ok(w1.bodies[1].velocity[1] > 0.3, 'balloon vx = ' .. w1.bodies[1].velocity[1])
end)

T.test('IMPORT_BODY: the given name replaces the file\'s', function()
  local w = load_source[[
bodies = {
  IMPORT_BODY('objects/tenis_ball.lua', { name = 'a', position = V3{0, 0, 1} }),
  IMPORT_BODY('objects/tenis_ball.lua', { name = 'b' }),
}
]]
  T.eq(#w.bodies, 2)
  T.eq(w.bodies[1].name, 'a')
  T.eq(w.bodies[2].name, 'b')
  T.eq(w.bodies.a, w.bodies[1])
  T.eq(w.bodies.b, w.bodies[2])
  T.eq(w.bodies.tennis_ball, nil, 'the file\'s name is not used')
  T.vnear(w.bodies.a.position, {0, 0, 1})
  run(w, 1)
end)

T.test('IMPORT_BODY requires a name', function()
  -- the same import with a name loads, so the failures are down to the name
  load_source[[bodies = { IMPORT_BODY('objects/tenis_ball.lua', { name = 'a' }) }]]
  T.raises(function()
    load_source[[bodies = { IMPORT_BODY('objects/tenis_ball.lua') }]]
  end, 'IMPORT_BODY needs a name: objects/tenis_ball%.lua', 'without params')
  T.raises(function()
    load_source[[bodies = { IMPORT_BODY('objects/tenis_ball.lua', { position = V3{0, 0, 1} }) }]]
  end, 'IMPORT_BODY needs a name: objects/tenis_ball%.lua', 'params without a name')
end)

T.test('IMPORT_BODY rejects a duplicated name', function()
  T.raises(function()
    load_source[[
bodies = {
  IMPORT_BODY('objects/tenis_ball.lua', { name = 'a' }),
  IMPORT_BODY('objects/tenis_ball.lua', { name = 'a' }),
}
]]
  end, 'duplicated name')
end)

T.test('BODY_FROM_NAME keeps finding the world\'s bodies after loading', function()
  local source = [[
bodies = { IMPORT_BODY('objects/tenis_ball.lua', { name = '%s' }) }
find = function ( name ) return BODY_FROM_NAME(name) end
]]
  local w1 = load_source(source:format('a'))
  local w2 = load_source(source:format('b'), true) -- with the same loader
  T.eq(w1.find('a'), w1.bodies.a, 'after another world loaded')
  T.eq(w2.find('b'), w2.bodies.b)
  T.raises(function() w1.find('b') end, 'unknown name: b', 'the other world\'s body')
end)

T.test('a world\'s surface needs neither params nor a generator', function()
  for _, case in ipairs{ {"{ generator = 'flat' }", 0}, {"{ params = { h0 = 1 } }", 1} } do
    local w = load_source('medium = { surface = ' .. case[1] .. ' }\n'
      .. "bodies = { IMPORT_BODY('objects/tenis_ball.lua', { name = 'a' }) }")
    T.eq(w.medium.surface.height(0, 0, 0), case[2], case[1])
    T.eq(w.medium.surface.generator, 'flat', case[1])
    run(w, 1)
  end
end)

T.test('a fluid force names its medium: the world\'s atmosphere or ocean', function()
  local function forces ( fluid_name )
    return load_source(([[
bodies = { IMPORT_BODY('objects/tenis_ball.lua', { name = 'a',
  forces = { { class = 'fluid.drag_shape.sphere', params = { radius = 1, medium = '%s' } } } }) }
]]):format(fluid_name)).bodies.a.forces
  end
  local w = load_source[[bodies = { IMPORT_BODY('objects/tenis_ball.lua', { name = 'a' }) }]]
  T.eq(w.bodies.a.forces.f1.medium, w.medium.ocean, 'the tennis ball floats in its world\'s ocean')
  T.eq(w.bodies.a.forces.d1_air.medium, w.medium.atmosphere, 'and has drag in its air')
  T.raises(function() forces('lava') end, 'unknown medium: lava')
  T.raises(function() forces('surface') end, 'unknown medium: surface', 'not a fluid')
end)
