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
      if i % 200 == 0 then w.write() end  -- once per simulated second
    end
    w.close()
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
  for _, k in ipairs{'IMPORT_BODY', 'BODY_FROM_NAME', 'V3', 'L', 'print', 'WORLD'} do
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

T.test('flight survives hitting the water', function()
  -- the glide ends in the sea at ~20 s: water forces ~850 times the air's
  for _, dt in ipairs{0.005, 0.001} do
    local w = load('world/flight.lua')
    run(w, 25, dt)
    local a = w.bodies.avion
    T.ok(a.position[3] < 0, 'in the water, z = ' .. a.position[3])
    T.ok(a.velocity:norm() < 2, 'stopped by the water, v = ' .. a.velocity:norm())
  end
end)

T.test('a world does not inherit the previous one\'s medium', function()
  load('world/balloon.lua')                 -- sets a 0.5 m/s wind
  local w = load('world/drop.lua', true)    -- no wind
  T.vnear(w.medium.atmosphere.current, {0, 0, 0})
end)

T.test('a world does not inherit the previous one\'s fields', function()
  load('world/pendulum.lua')                -- a world force, camera, box colours
  local w = load('world/flight.lua', true)  -- none of them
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
        T.eq(f.medium, w.medium, b.name .. ' force uses its world\'s medium')
      end
    end
  end
  run(w1, 10)                               -- the balloon drifts with its wind
  T.ok(w1.bodies[1].velocity[1] > 0.3, 'balloon vx = ' .. w1.bodies[1].velocity[1])
end)

T.test('loader.load_body builds a body on its own', function()
  T.reset_modules()
  local loader = require('loader')
  local b = T.quiet(loader.load_body, 'objects/tenis_ball.lua')
  T.eq(b.name, 'tennis_ball', 'the file\'s name')
  T.ok(b.forces.f1 and b.forces.d1, 'forces registered by name')
  T.ok(b.forces.f1.medium, 'forces have a medium')
  b = T.quiet(loader.load_body, 'objects/tenis_ball.lua', {name = 'x', position = require('fsim.vec3').new{0, 0, 3}})
  T.eq(b.name, 'x')
  T.vnear(b.position, {0, 0, 3})
  -- it floats on its own
  for _ = 1, 2000 do
    b:apply_forces(0, 0.005)
    b:update(0.005)
  end
  T.ok(b.position[3] > -0.1 and b.position[3] < 0.1, 'floats: z = ' .. b.position[3])
end)

T.test('IMPORT_BODY without a name: an anonymous body', function()
  local path = os.tmpname()
  local f = assert(io.open(path, 'w'))
  f:write([[
bodies = {
  IMPORT_BODY('objects/tenis_ball.lua', { position = V3{0, 0, 1} }),
  IMPORT_BODY('objects/tenis_ball.lua'),
  IMPORT_BODY('objects/tenis_ball.lua', { name = 'named' }),
}
]])
  f:close()
  local ok, w = pcall(load, path)
  os.remove(path)
  T.ok(ok, tostring(w))
  T.eq(#w.bodies, 3)
  T.eq(w.bodies[1].name, nil, 'unnamed')
  T.eq(w.bodies[2].name, nil, 'unnamed')
  T.eq(w.bodies.named, w.bodies[3])
  T.eq(w.bodies.tennis_ball, nil, 'the file\'s name is not used')
  run(w, 1)
end)
