local T = require 'tests.lib'
local fluid = require 'fsim.fluid'
local medium = require 'fsim.medium'
local rbody = require 'fsim.rigid_body'
local inertia = require 'fsim.inertia'
local vec3 = require 'fsim.vec3'
local quat = require 'fsim.quaternion'

local PI, g = math.pi, 9.8
local RHO_W = 1025

-- medium.surface is the default flat sea at z = 0
local function rho_air ( z ) return (medium.atmosphere.density_pressure_temperature(vec3.new{0, 0, z})) end

-- the fluids a fluid force can be in
local air, water = medium.atmosphere, medium.ocean

local function body ( t, mass )
  t = t or {}
  t.inertia = inertia.element.from_shape('solid_sphere', {radius = 0.5, mass = mass or 1})
  return rbody.new(t)
end

-- drag_shape.sphere ---------------------------------------------------------

T.test('sphere drag in air: 1/2 rho v^2 Cd A, against the motion', function()
  local b = body{position = vec3.new{0, 0, 10}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.sphere{medium = air, body = b, radius = 0.5}.apply(0)
  local F = 0.5 * rho_air(10) * 100 * 0.47 * PI * 0.25
  T.vnear(b.force, {-F, 0, 0}, 1e-9)
end)

T.test('sphere drag in water uses water density', function()
  local b = body{position = vec3.new{0, 0, -10}, velocity = vec3.new{0, 0, -2}}
  fluid.drag_shape.sphere{medium = water, body = b, radius = 0.5}.apply(0)
  T.vnear(b.force, {0, 0, 0.5 * RHO_W * 4 * 0.47 * PI * 0.25}, 1e-9)
end)

T.test('drag is relative to the current', function()
  local saved = medium.atmosphere.current:clone()
  medium.atmosphere.current:set(3, 0, 0)
  local b = body{position = vec3.new{0, 0, 10}, velocity = vec3.new{3, 0, 0}}
  fluid.drag_shape.sphere{medium = air, body = b, radius = 0.5}.apply(0)
  medium.atmosphere.current:set(saved[1], saved[2], saved[3])
  T.vnear(b.force, {0, 0, 0})
end)

T.test('sphere drag uses the velocity of its placement, damping spin', function()
  -- spinning in place at 2 rad/s about z: the shape at x=1 moves at 2 m/s along y
  local b = body{position = vec3.new{0, 0, 10}, angular_velocity = vec3.new{0, 0, 2}}
  fluid.drag_shape.sphere{medium = air, body = b, radius = 0.5, placement = vec3.new{1, 0, 0}}.apply(0)
  local F = 0.5 * rho_air(10) * 4 * 0.47 * PI * 0.25
  T.vnear(b.force, {0, -F, 0}, 1e-9)
  T.vnear(b.torque, {0, 0, -F}, 1e-9, 'against the spin')
end)

-- floater.sphere ------------------------------------------------------------

local V = 4/3 * PI * 0.5^3

T.test('floater fully submerged: rho_water V g up', function()
  local b = body{position = vec3.new{0, 0, -10}}
  fluid.floater.sphere{medium = water, body = b, radius = 0.5, ro = 0}.apply(0)
  T.vnear(b.force, {0, 0, RHO_W * V * g}, 1e-9)
end)

T.test('floater contents density counts as weight', function()
  local b = body{position = vec3.new{0, 0, -10}}
  fluid.floater.sphere{medium = water, body = b, radius = 0.5, ro = RHO_W}.apply(0)
  T.vnear(b.force, {0, 0, 0}, 1e-9, 'filled with water: neutral')
end)

T.test('floater in air: hot air balloon lift', function()
  local b = body{position = vec3.new{0, 0, 100}}
  fluid.floater.sphere{medium = air, body = b, radius = 0.5, ro = 1.0}.apply(0)
  T.near(b.force[3], (rho_air(100) - 1.0) * V * g, 1e-9)
end)

-- a floater in each fluid
local function floaters ( t )
  for _, fluid_in in ipairs{water, air} do
    t.medium = fluid_in
    fluid.floater.sphere(t).apply(0)
  end
end

T.test('floater half submerged: each counts the half in its fluid', function()
  local b = body{position = vec3.new{0, 0, 0}}
  fluid.floater.sphere{medium = water, body = b, radius = 0.5, ro = 0}.apply(0)
  T.rnear(b.force[3], V/2 * RHO_W * g, 1e-9, 'the water one: the half below')
  fluid.floater.sphere{medium = air, body = b, radius = 0.5, ro = 0}.apply(0)
  T.rnear(b.force[3], V/2 * (RHO_W + 1.225) * g, 1e-4, 'and the air one: the half above')
  T.vnear(b.torque, {0, 0, 0}, 1e-9)
end)

T.test('floater cutting the surface: buoyancy acts through the centre when tilted', function()
  local b = body{position = vec3.new{0, 0, 0.1}, orientation = quat.from_axis_angle(vec3.new{1, 0, 0}, math.rad(60))}
  floaters{body = b, radius = 0.5, ro = 0}
  T.ok(b.force[3] > 0)
  T.vnear(b.torque, {0, 0, 0}, 1e-9)
end)

T.test('floater cutting the surface: lever arm of an offset sphere when tilted', function()
  -- rolled 90 deg about x, the sphere 1 m below the centre of mass in design
  -- space ends up 1 m along +y in the world, half submerged
  local b = body{orientation = quat.from_axis_angle(vec3.new{1, 0, 0}, math.rad(90))}
  floaters{body = b, radius = 0.5, ro = 0, placement = vec3.new{0, 0, -1}}
  local F = b.force[3]
  T.rnear(F, V/2 * (RHO_W + 1.225) * g, 1e-4)
  -- vertical forces acting 1 m along y: world torque (F, 0, 0), also (F, 0, 0) in body space
  T.vnear(b.torque, {F, 0, 0}, 1e-9)
end)

-- a 10 kg ball of radius 0.2 (density ~298 kg/m^3), with a floater and a
-- drag in each fluid
local function solid_ball ( z )
  local b = rbody.new{
    inertia = inertia.element.from_shape('solid_sphere', {radius = 0.2, mass = 10}),
    position = vec3.new{0, 0, z}, gravity = true,
  }
  local floats, drags = {}, {}
  for _, fluid_in in ipairs{water, air} do
    floats[#floats+1] = fluid.floater.sphere{medium = fluid_in, body = b, radius = 0.2, ro = 0}
    drags[#drags+1] = fluid.drag_shape.sphere{medium = fluid_in, body = b, radius = 0.2}
  end
  return b, floats, drags
end

-- height where buoyancy balances weight, by bisection
local function float_height ()
  local b, floats = solid_ball(0)
  local lo, hi = -0.2, 0.2
  for _ = 1, 60 do
    local mid = (lo + hi) / 2
    b.position:set(0, 0, mid); b.force:set(0, 0, 0)
    for _, f in ipairs(floats) do f.apply(0) end
    if b.force[3] > 10 * g then lo = mid else hi = mid end
  end
  return lo
end

T.test('solid ball floats with submerged fraction = density ratio', function()
  local r, vol = 0.2, 4/3 * PI * 0.2^3
  local d = r - float_height()  -- submerged depth
  local submerged = PI * d * d * (3 * r - d) / 3
  local ro_ball, ro_air = 10 / vol, 1.225
  -- Archimedes, counting the air buoyancy on the dry part
  T.near(submerged / vol, (ro_ball - ro_air) / (RHO_W - ro_air), 1e-4)
end)

T.test('dropped ball bobs around its float line', function()
  local z_eq = float_height()
  local b, floats, drags = solid_ball(1)
  local ranges = {}
  for window = 1, 3 do  -- of 10 s
    local lo, hi = math.huge, -math.huge
    for _ = 1, 5000 do
      for _, f in ipairs(floats) do f.apply(0) end
      for _, f in ipairs(drags) do f.apply(0) end
      b:update(0.002)
      lo, hi = math.min(lo, b.position[3]), math.max(hi, b.position[3])
    end
    ranges[window] = {lo, hi}
  end
  -- only the water's quadratic drag on the part in it damps it, so it is
  -- still bobbing, less and less, centred on the float line
  for w = 2, 3 do
    T.near((ranges[w][1] + ranges[w][2]) / 2, z_eq, 0.001, 'centred, from ' .. (10 * w - 10) .. ' s')
  end
  local function width ( w ) return ranges[w][2] - ranges[w][1] end
  T.ok(width(3) < 0.6 * width(2), 'settling')
  T.ok(width(3) < 0.03, 'within 3 cm from 20 s: ' .. width(3))
end)

-- foil.wing -----------------------------------------------------------------

local function wing_body ( pitch_deg, z, speed )
  -- pitch nose up by rotating about -y
  return body{
    position = vec3.new{0, 0, z or 100},
    velocity = vec3.new{speed or 20, 0, 0},
    orientation = quat.from_axis_angle(vec3.new{0, -1, 0}, math.rad(pitch_deg)),
  }
end

local function wing ( b, fluid_in )
  return fluid.foil.wing{medium = fluid_in or air, body = b, aero_data = 'polar_generator',
    aero_data_params = 'SYMMETRICAL', span = 10, area = 10}
end

T.test('wing: angle of attack equals pitch in level flight', function()
  local w = wing(wing_body(5))
  w.apply(0)
  T.near(math.deg(w.aoa), 5, 1e-9)
end)

T.test('wing: lift up and perpendicular, drag against the flow', function()
  local b = wing_body(5)
  local w = wing(b)
  w.apply(0)
  local aero = require('fsim.polar_generator').get_aerodata('SYMMETRICAL')
  local Cl, Cd = aero.sample(math.rad(5))
  local q = 0.5 * rho_air(100) * 400 * 10
  local AR = 10
  T.vnear(w.lift, {0, 0, Cl * q}, 1e-6)
  T.vnear(w.drag, {-(Cd + Cl * Cl / (PI * AR)) * q, 0, 0}, 1e-6)
  T.vnear(b.force, w.lift + w.drag, 1e-6)
end)

T.test('wing: negative angle of attack gives negative lift', function()
  local w = wing(wing_body(-5))
  w.apply(0)
  T.near(math.deg(w.aoa), -5, 1e-9)
  T.ok(w.lift[3] < 0)
end)

T.test('wing: no force without airflow', function()
  local b = wing_body(5, 100, 0)
  wing(b).apply(0)
  T.vnear(b.force, {0, 0, 0})
end)

T.test('wing: flow along the normal gives finite force', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{0, 0, -10}}
  wing(b).apply(0)
  T.finite(b.force)
  T.vnear({b.force[1], b.force[2]}, {0, 0}, 1e-9)
  T.ok(b.force[3] > 0, 'pure drag, upward')
  for d = 80, 100, 0.25 do
    b = wing_body(d)
    wing(b).apply(0)
    T.finite(b.force, 'pitch ' .. d)
  end
end)

T.test('wing underwater works as a hydrofoil', function()
  local in_air, in_water = wing_body(5, 100, 2), wing_body(5, -10, 2)
  wing(in_air).apply(0); wing(in_water, water).apply(0)
  T.rnear(in_water.force[3] / in_air.force[3], RHO_W / rho_air(100), 1e-9)
end)

-- a wing with the default axes on an unrotated body, moving so that the flow
-- comes at aoa_deg
local function wing_in_flow ( aoa_deg, aero_data, aero_data_params )
  local a = math.rad(aoa_deg)
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{20 * math.cos(a), 0, -20 * math.sin(a)}}
  local w = fluid.foil.wing{medium = air, body = b, aero_data = aero_data or 'polar_generator',
    aero_data_params = aero_data_params or 'SYMMETRICAL', span = 10, area = 10}
  w.apply(0)
  return w, b
end

T.test('wing: angle of attack covers the whole circle', function()
  for _, d in ipairs{-179, -135, -90, -45, -5, 0, 5, 45, 90, 135, 175, 179} do
    T.near(math.deg((wing_in_flow(d)).aoa), d, 1e-9, 'flow at ' .. d)
  end
end)

T.test('wing: flow from the trailing edge uses that part of the polar', function()
  local aero = require('fsim.polar_db').get_aerodata('AIRFOIL_PREP')
  local q, AR = 0.5 * rho_air(100) * 400 * 10, 10
  for _, d in ipairs{175, 150, 120, -120, -175} do
    local w = wing_in_flow(d, 'polar_db', 'AIRFOIL_PREP')
    local a = math.rad(d)
    local Cl, Cd = aero.sample(a)
    -- lift: the flow direction turned 90º about the span, as in the polars
    T.vnear(w.lift, {Cl * q * math.sin(a), 0, Cl * q * math.cos(a)}, 1e-6, 'lift at ' .. d)
    T.vnear(w.drag, {-(Cd + Cl * Cl / (PI * AR)) * q * math.cos(a), 0,
      (Cd + Cl * Cl / (PI * AR)) * q * math.sin(a)}, 1e-6, 'drag at ' .. d)
  end
  -- a cambered foil lifts much less going backwards
  local fwd, bwd = wing_in_flow(5, 'polar_db', 'AIRFOIL_PREP'), wing_in_flow(175, 'polar_db', 'AIRFOIL_PREP')
  T.ok(math.abs(bwd.lift[3]) < 0.25 * fwd.lift[3])
end)

T.test('wing: flow from one side pushes towards the other, from either edge', function()
  for _, d in ipairs{10, 30, 60, 120, 150, 170} do
    local _, b = wing_in_flow(d)
    T.ok(b.force[3] > 0, 'from below at ' .. d)
    _, b = wing_in_flow(-d)
    T.ok(b.force[3] < 0, 'from above at ' .. -d)
  end
end)

T.test('wing: flow along the span gives drag only', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{0, 20, 0}}
  local w = wing(b)
  w.apply(0)
  T.near(w.aoa, 0)
  T.vnear(w.lift, {0, 0, 0})
  T.vnear({b.force[1], b.force[3]}, {0, 0}, 1e-9)
  T.ok(b.force[2] < 0)
end)

T.test('wing: axes can be set, e.g. a vertical fin', function()
  -- normal to the left, flow from the left at 5º
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{20, -20 * math.tan(math.rad(5)), 0}}
  local w = fluid.foil.wing{medium = air, body = b, span = 10, area = 10,
    normal = vec3.new{0, 1, 0}, forward = vec3.new{1, 0, 0}}
  w.apply(0)
  T.near(math.deg(w.aoa), 5, 1e-9)
  T.ok(w.lift[2] > 0)
  T.near(w.lift[3], 0, 1e-9)
  T.raises(function()
    fluid.foil.wing{medium = air, body = b, normal = vec3.new{0, 0, 1}, forward = vec3.new{1, 0, 1}}
  end, 'perpendicular')
end)

T.test('wing: defaults to the symmetrical polar_generator profile', function()
  local b1, b2 = wing_body(5), wing_body(5)
  fluid.foil.wing{medium = air, body = b1, span = 10, area = 10}.apply(0)
  wing(b2).apply(0)
  T.vnear(b1.force, b2.force, 0)
end)

-- drag_shape.projectile -----------------------------------------------------

T.test('projectile: minimum drag when aligned with the flow', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.projectile{medium = air, body = b, forward = vec3.new{1, 0, 0}, width = 0.5, length = 4}.apply(0)
  T.vnear(b.force, {-0.5 * rho_air(100) * 100 * 0.1 * 0.25, 0, 0}, 1e-9)
end)

T.test('projectile drag uses the velocity of its placement, damping spin', function()
  local b = body{position = vec3.new{0, 0, 100}, angular_velocity = vec3.new{0, 0, 2}}
  fluid.drag_shape.projectile{medium = air, body = b, forward = vec3.new{0, 1, 0}, width = 0.5, length = 4,
    placement = vec3.new{1, 0, 0}}.apply(0)
  local F = 0.5 * rho_air(100) * 4 * 0.1 * 0.25  -- aligned with the flow: Cd_min, width^2
  T.vnear(b.force, {0, -F, 0}, 1e-9)
  T.vnear(b.torque, {0, 0, -F}, 1e-9, 'against the spin')
end)

T.test('projectile without forward uses the default', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.projectile{medium = air, body = b}.apply(0)
  T.ok(b.force[1] < 0)
  T.vnear({b.force[2], b.force[3]}, {0, 0}, 1e-12, 'aligned: drag along the flow')
end)

T.test('projectile: the same drag tail first as nose first', function()
  -- the shape is the same seen from either end: what counts is the flow's
  -- angle to the axis, not which end it meets
  local function drag ( vx, vy )
    local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{vx, vy, 0}}
    fluid.drag_shape.projectile{medium = air, body = b, width = 0.5, length = 4}.apply(0)
    return b.force
  end
  T.vnear(drag(-10, 0), {0.5 * rho_air(100) * 100 * 0.1 * 0.25, 0, 0}, 1e-9, 'tail first: Cd_min, width^2')
  local c, s = 10 * math.cos(math.rad(10)), 10 * math.sin(math.rad(10))
  local nose, tail = drag(c, s), drag(-c, s)
  T.vnear(tail, {-nose[1], nose[2], 0}, 1e-9, '10 deg off the axis, either end')
end)

-- fluids ---------------------------------------------------------------------

T.test('a fluid force acts only on what of it is in its fluid', function()
  -- a sphere's drag: half in the water, half what it is all in it
  local function drag ( z )
    local b = body{position = vec3.new{0, 0, z}, velocity = vec3.new{2, 0, 0}}
    fluid.drag_shape.sphere{medium = water, body = b, radius = 0.5}.apply(0)
    return b.force[1]
  end
  T.rnear(drag(0), drag(-10) / 2, 1e-12, 'half in')
  T.eq(drag(10), 0, 'out of it')
  -- air forces do nothing under water, water forces nothing in the air
  for _, case in ipairs{ {air, -10, 'air'}, {water, 10, 'water'} } do
    local b = body{position = vec3.new{0, 0, case[2]}, velocity = vec3.new{20, 0, -2}}
    fluid.foil.wing{medium = case[1], body = b, span = 10, area = 10}.apply(0)
    fluid.drag_shape.projectile{medium = case[1], body = b}.apply(0)
    fluid.drag_shape.sphere{medium = case[1], body = b, radius = 0.5}.apply(0)
    fluid.floater.sphere{medium = case[1], body = b, radius = 0.5}.apply(0)
    T.vnear(b.force, {0, 0, 0}, 0, case[3] .. ' forces out of it')
  end
end)

T.test('a force without a medium is refused', function()
  local new = {
    ['drag_shape.sphere'] = fluid.drag_shape.sphere,
    ['drag_shape.projectile'] = fluid.drag_shape.projectile,
    ['foil.wing'] = fluid.foil.wing,
    ['floater.sphere'] = fluid.floater.sphere,
  }
  local b = body()
  for name, f in pairs(new) do
    T.raises(function() f{body = b, radius = 0.5} end, 'medium', name)
    T.raises(function() f{body = b, radius = 0.5, medium = medium} end, 'medium', name .. ': a fluid, not the whole medium')
  end
end)
