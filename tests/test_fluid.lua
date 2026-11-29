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

local function body ( t, mass )
  t = t or {}
  t.inertia = inertia.element.from_shape('solid_sphere', {radius = 0.5, mass = mass or 1})
  return rbody.new(t)
end

-- drag_shape.sphere ---------------------------------------------------------

T.test('sphere drag in air: 1/2 rho v^2 Cd A, against the motion', function()
  local b = body{position = vec3.new{0, 0, 10}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5}.apply(0)
  local F = 0.5 * rho_air(10) * 100 * 0.47 * PI * 0.25
  T.vnear(b.force, {-F, 0, 0}, 1e-9)
end)

T.test('sphere drag in water uses water density', function()
  local b = body{position = vec3.new{0, 0, -10}, velocity = vec3.new{0, 0, -2}}
  fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5}.apply(0)
  T.vnear(b.force, {0, 0, 0.5 * RHO_W * 4 * 0.47 * PI * 0.25}, 1e-9)
end)

T.test('drag is relative to the current', function()
  local saved = medium.atmosphere.current:clone()
  medium.atmosphere.current:set(3, 0, 0)
  local b = body{position = vec3.new{0, 0, 10}, velocity = vec3.new{3, 0, 0}}
  fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5}.apply(0)
  medium.atmosphere.current:set(saved[1], saved[2], saved[3])
  T.vnear(b.force, {0, 0, 0})
end)

T.test('sphere drag uses the velocity of its placement, damping spin', function()
  -- spinning in place at 2 rad/s about z: the shape at x=1 moves at 2 m/s along y
  local b = body{position = vec3.new{0, 0, 10}, angular_velocity = vec3.new{0, 0, 2}}
  fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5, placement = vec3.new{1, 0, 0}}.apply(0)
  local F = 0.5 * rho_air(10) * 4 * 0.47 * PI * 0.25
  T.vnear(b.force, {0, -F, 0}, 1e-9)
  T.vnear(b.torque, {0, 0, -F}, 1e-9, 'against the spin')
end)

-- floater.sphere ------------------------------------------------------------

local V = 4/3 * PI * 0.5^3

T.test('floater fully submerged: rho_water V g up', function()
  local b = body{position = vec3.new{0, 0, -10}}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = 0}.apply(0)
  T.vnear(b.force, {0, 0, RHO_W * V * g}, 1e-9)
end)

T.test('floater contents density counts as weight', function()
  local b = body{position = vec3.new{0, 0, -10}}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = RHO_W}.apply(0)
  T.vnear(b.force, {0, 0, 0}, 1e-9, 'filled with water: neutral')
end)

T.test('floater in air: hot air balloon lift', function()
  local b = body{position = vec3.new{0, 0, 100}}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = 1.0}.apply(0)
  T.near(b.force[3], (rho_air(100) - 1.0) * V * g, 1e-9)
end)

T.test('floater half submerged: half the volume in each medium', function()
  local b = body{position = vec3.new{0, 0, 0}}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = 0}.apply(0)
  T.rnear(b.force[3], V/2 * (RHO_W + 1.225) * g, 1e-4)
  T.vnear(b.torque, {0, 0, 0}, 1e-9)
end)

T.test('floater cutting the surface: buoyancy acts through the centre when tilted', function()
  local b = body{position = vec3.new{0, 0, 0.1}, orientation = quat.from_axis_angle(vec3.new{1, 0, 0}, math.rad(60))}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = 0}.apply(0)
  T.ok(b.force[3] > 0)
  T.vnear(b.torque, {0, 0, 0}, 1e-9)
end)

T.test('floater cutting the surface: lever arm of an offset sphere when tilted', function()
  -- rolled 90 deg about x, the sphere 1 m below the centre of mass in design
  -- space ends up 1 m along +y in the world, half submerged
  local b = body{orientation = quat.from_axis_angle(vec3.new{1, 0, 0}, math.rad(90))}
  fluid.floater.sphere{medium = medium, body = b, radius = 0.5, ro = 0, placement = vec3.new{0, 0, -1}}.apply(0)
  local F = b.force[3]
  T.rnear(F, V/2 * (RHO_W + 1.225) * g, 1e-4)
  -- vertical forces acting 1 m along y: world torque (F, 0, 0), also (F, 0, 0) in body space
  T.vnear(b.torque, {F, 0, 0}, 1e-9)
end)

-- a 10 kg ball of radius 0.2 (density ~298 kg/m^3)
local function solid_ball ( z )
  local b = rbody.new{
    inertia = inertia.element.from_shape('solid_sphere', {radius = 0.2, mass = 10}),
    position = vec3.new{0, 0, z}, gravity = true,
  }
  return b, fluid.floater.sphere{medium = medium, body = b, radius = 0.2, ro = 0}, fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.2}
end

-- height where buoyancy balances weight, by bisection
local function float_height ()
  local b, floater = solid_ball(0)
  local lo, hi = -0.2, 0.2
  for _ = 1, 60 do
    local mid = (lo + hi) / 2
    b.position:set(0, 0, mid); b.force:set(0, 0, 0)
    floater.apply(0)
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
  local b, floater, drag = solid_ball(1)
  local lo, hi = math.huge, -math.huge
  for i = 1, 15000 do  -- 30 s
    floater.apply(0); drag.apply(0); b:update(0.002)
    if i > 10000 then lo, hi = math.min(lo, b.position[3]), math.max(hi, b.position[3]) end
  end
  -- only quadratic drag damps it, so it is still bobbing slightly
  T.near(lo, z_eq, 0.005)
  T.near(hi, z_eq, 0.005)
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

local function wing ( b )
  return fluid.foil.wing{medium = medium, body = b, aero_data = 'polar_generator',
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
  local air, water = wing_body(5, 100, 2), wing_body(5, -10, 2)
  wing(air).apply(0); wing(water).apply(0)
  T.rnear(water.force[3] / air.force[3], RHO_W / rho_air(100), 1e-9)
end)

-- a wing with the default axes on an unrotated body, moving so that the flow
-- comes at aoa_deg
local function wing_in_flow ( aoa_deg, aero_data, aero_data_params )
  local a = math.rad(aoa_deg)
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{20 * math.cos(a), 0, -20 * math.sin(a)}}
  local w = fluid.foil.wing{medium = medium, body = b, aero_data = aero_data or 'polar_generator',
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
  local w = fluid.foil.wing{medium = medium, body = b, span = 10, area = 10,
    normal = vec3.new{0, 1, 0}, forward = vec3.new{1, 0, 0}}
  w.apply(0)
  T.near(math.deg(w.aoa), 5, 1e-9)
  T.ok(w.lift[2] > 0)
  T.near(w.lift[3], 0, 1e-9)
  T.raises(function()
    fluid.foil.wing{medium = medium, body = b, normal = vec3.new{0, 0, 1}, forward = vec3.new{1, 0, 1}}
  end, 'perpendicular')
end)

T.test('wing: defaults to the symmetrical polar_generator profile', function()
  local b1, b2 = wing_body(5), wing_body(5)
  fluid.foil.wing{medium = medium, body = b1, span = 10, area = 10}.apply(0)
  wing(b2).apply(0)
  T.vnear(b1.force, b2.force, 0)
end)

-- drag_shape.projectile -----------------------------------------------------

T.test('projectile: minimum drag when aligned with the flow', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.projectile{medium = medium, body = b, forward = vec3.new{1, 0, 0}, width = 0.5, length = 4}.apply(0)
  T.vnear(b.force, {-0.5 * rho_air(100) * 100 * 0.1 * 0.25, 0, 0}, 1e-9)
end)

T.test('projectile drag uses the velocity of its placement, damping spin', function()
  local b = body{position = vec3.new{0, 0, 100}, angular_velocity = vec3.new{0, 0, 2}}
  fluid.drag_shape.projectile{medium = medium, body = b, forward = vec3.new{0, 1, 0}, width = 0.5, length = 4,
    placement = vec3.new{1, 0, 0}}.apply(0)
  local F = 0.5 * rho_air(100) * 4 * 0.1 * 0.25  -- aligned with the flow: Cd_min, width^2
  T.vnear(b.force, {0, -F, 0}, 1e-9)
  T.vnear(b.torque, {0, 0, -F}, 1e-9, 'against the spin')
end)

T.test('projectile without forward uses the default', function()
  local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{10, 0, 0}}
  fluid.drag_shape.projectile{medium = medium, body = b}.apply(0)
  T.ok(b.force[1] < 0)
  T.vnear({b.force[2], b.force[3]}, {0, 0}, 1e-12, 'aligned: drag along the flow')
end)

T.test('projectile: the same drag tail first as nose first', function()
  -- the shape is the same seen from either end: what counts is the flow's
  -- angle to the axis, not which end it meets
  local function drag ( vx, vy )
    local b = body{position = vec3.new{0, 0, 100}, velocity = vec3.new{vx, vy, 0}}
    fluid.drag_shape.projectile{medium = medium, body = b, width = 0.5, length = 4}.apply(0)
    return b.force
  end
  T.vnear(drag(-10, 0), {0.5 * rho_air(100) * 100 * 0.1 * 0.25, 0, 0}, 1e-9, 'tail first: Cd_min, width^2')
  local c, s = 10 * math.cos(math.rad(10)), 10 * math.sin(math.rad(10))
  local nose, tail = drag(c, s), drag(-c, s)
  T.vnear(tail, {-nose[1], nose[2], 0}, 1e-9, '10 deg off the axis, either end')
end)

-- stiff fluid forces ---------------------------------------------------------

T.test('drag in water stays stable with a large step (implicit drag)', function()
  -- light sphere fast under water: an explicit step would reverse its
  -- velocity by ~1900 m/s. The linearly implicit step of quadratic drag
  -- gives 1/v = 1/v0 + k t at every step, the exact solution.
  local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{10, 0, 0}}, 1)
  local s = fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5}
  local k = 0.5 * RHO_W * 0.47 * PI * 0.25 / 1  -- 0.5 rho Cd A / m
  local dt = 0.1
  for n = 1, 20 do
    s.apply(0)
    b:update(dt)
    T.rnear(b.velocity[1], 1 / (1 / 10 + k * n * dt), 1e-9, 'step ' .. n)
  end
end)

T.test('the implicit step barely changes forces the step resolves', function()
  -- a 100 kg body with a 10 m^2 wing in air: a 1 ms step changes its speed
  -- by ~0.05%, and so does the implicit step to its drag. The step does not
  -- overshoot the lift, which is left as is.
  local b = body({position = vec3.new{0, 0, 100}, velocity = vec3.new{20, 0, 0},
    orientation = quat.from_axis_angle(vec3.new{0, -1, 0}, math.rad(5))}, 100)
  wing(b).apply(0)
  local F = b.force:clone() -- as computed: the body scales it in update
  b:update(0.001)
  local applied = (b.velocity - vec3.new{20, 0, 0}) * (100 / 0.001)
  -- flying along x: drag is along -x, lift along z
  T.rnear(applied[3], F[3], 1e-12, 'lift')
  T.ok(applied[1] > F[1], 'less drag')
  T.rnear(applied[1], F[1], 1e-3, 'drag')
end)

T.test('a drag split over several forces on one body acts as the whole', function()
  -- the same sphere area in 1, 2 or 4 forces at one point of a light body in
  -- water, with a large step: each alone would about stop the point in one
  -- step, so unless they are limited together, they throw it back
  local function run ( n )
    local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{5, 0, 0}}, 0.01)
    local fs = {}
    for i = 1, n do
      fs[i] = fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5 / math.sqrt(n)}
    end
    local vs = {}
    for k = 1, 50 do
      for i = 1, n do fs[i].apply(0) end
      b:update(0.005)
      vs[k] = b.velocity[1]
    end
    return vs
  end
  local whole = run(1)
  for _, n in ipairs{2, 4} do
    local vs = run(n)
    for k = 1, #whole do T.rnear(vs[k], whole[k], 1e-9, n .. ' forces, step ' .. k) end
  end
end)

T.test('a wing split in parts on one body acts as the whole', function()
  -- as in the test below, with the wing in 1, 2 or 4 parts at one point:
  -- each part alone would just turn the flow onto the chord
  local function run ( n )
    local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{4, 0, -1}}, 100)
    local ws = {}
    for i = 1, n do
      ws[i] = fluid.foil.wing{medium = medium, body = b, aero_data = 'polar_generator',
        aero_data_params = 'SYMMETRICAL', span = 10, area = 32 / n, drag_multiplier = 0}
    end
    local aoas = {}
    for k = 1, 100 do
      for i = 1, n do ws[i].apply(0) end
      b:update(0.001)
      aoas[k] = ws[1].aoa
    end
    return aoas, b.velocity:norm()
  end
  local whole, speed = run(1)
  for _, n in ipairs{2, 4} do
    local aoas, s = run(n)
    for k = 1, #whole do T.near(aoas[k], whole[k], 1e-9, n .. ' parts, step ' .. k) end
    T.rnear(s, speed, 1e-9, n .. ' parts: speed')
  end
end)

T.test('a wing in water does not swing from side to side, step after step', function()
  -- across the flow, lift in water is stiff: on this 100 kg body, a 1 ms
  -- explicit step would push the wing across the flow ~3.5 times faster than
  -- it was crossing it, swinging the angle of attack past 0 and back. No
  -- drag, so the speed (and the stiffness) stays.
  local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{4, 0, -1}}, 100)
  local w = fluid.foil.wing{medium = medium, body = b, aero_data = 'polar_generator',
    aero_data_params = 'SYMMETRICAL', span = 10, area = 32, drag_multiplier = 0}
  local dt = 0.001
  local speed0 = b.velocity:norm()
  for n = 1, 500 do
    w.apply(0)
    b:update(dt)
    if n >= 5 then
      -- the symmetrical foil settles with the flow along the chord
      T.ok(math.abs(math.deg(w.aoa)) < 0.5, 'step ' .. n .. ': aoa = ' .. math.deg(w.aoa))
    end
  end
  T.rnear(b.velocity:norm(), speed0, 0.05, 'lift does not pump up the speed')
end)

T.test('a wing in water with the flow from its trailing edge settles too', function()
  -- the symmetrical foil has no lift at +-180 deg either: the lift turns the
  -- flow (here from 166 deg) onto it, across the +-180 wrap, not past it
  local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{-4, 0, -1}}, 100)
  local w = fluid.foil.wing{medium = medium, body = b, aero_data = 'polar_generator',
    aero_data_params = 'SYMMETRICAL', span = 10, area = 32, drag_multiplier = 0}
  local speed0 = b.velocity:norm()
  for n = 1, 500 do
    w.apply(0)
    b:update(0.001)
    if n >= 5 then
      T.ok(math.abs(math.deg(w.aoa)) > 179.5, 'step ' .. n .. ': aoa = ' .. math.deg(w.aoa))
    end
  end
  T.rnear(b.velocity:norm(), speed0, 0.05, 'lift does not pump up the speed')
end)

T.test('the implicit step accounts for rotation', function()
  -- drag far from the centre of gravity also spins the body, so the point
  -- responds as a much lighter mass (here ~11 g). Drag only takes energy:
  -- with the step sized by that effective mass, the kinetic energy drops at
  -- every step, however large the step. (Not to ~0: the point acts as a
  -- pivot, and the body keeps swinging about it.)
  local b = body({position = vec3.new{0, 0, -10}, velocity = vec3.new{0, 10, 0}}, 1)
  local s = fluid.drag_shape.sphere{medium = medium, body = b, radius = 0.5, placement = vec3.new{3, 0, 0}}
  local I = 0.4 * 1 * 0.5^2  -- solid sphere
  local function energy () return 0.5 * b.velocity:norm_sq() + 0.5 * I * b.angular_velocity:norm_sq() end
  local e = energy()
  for n = 1, 50 do
    s.apply(0)
    b:update(0.1)
    T.ok(energy() < e, 'energy grew at step ' .. n)
    e = energy()
  end
  T.finite(b.velocity); T.finite(b.angular_velocity)
end)

T.test('a force without a medium is refused', function()
  local new = {
    ['drag_shape.sphere'] = fluid.drag_shape.sphere,
    ['drag_shape.projectile'] = fluid.drag_shape.projectile,
    ['foil.wing'] = fluid.foil.wing,
    ['floater.sphere'] = fluid.floater.sphere,
  }
  for name, f in pairs(new) do
    T.raises(function() f{radius = 0.5} end, 'medium', name)
  end
end)
