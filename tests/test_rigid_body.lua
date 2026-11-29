local T = require 'tests.lib'
local rbody = require 'fsim.rigid_body'
local inertia = require 'fsim.inertia'
local vec3 = require 'fsim.vec3'
local quat = require 'fsim.quaternion'

local X, Z = vec3.new{1, 0, 0}, vec3.new{0, 0, 1}

-- solid sphere with I = 1 about every axis
local function unit_body ( t )
  t = t or {}
  t.inertia = t.inertia or inertia.element.from_shape('solid_sphere', {radius = 1, mass = 2.5})
  return rbody.new(t)
end

local function steps ( b, n, dt, each )
  for _ = 1, n do
    if each then each(b) end
    b:update(dt)
  end
end

local function random_vec () return vec3.new{math.random()*2-1, math.random()*2-1, math.random()*2-1} end

T.test('new fills in state', function()
  local b = unit_body()
  T.vnear(b.position, {0, 0, 0})
  T.vnear(b.velocity, {0, 0, 0})
  T.vnear(b.angular_velocity, {0, 0, 0})
  T.vnear(b.orientation, {0, 0, 0, 1})
end)

T.test('free fall under gravity', function()
  local b = unit_body{gravity = true, position = vec3.new{0, 0, 100}}
  steps(b, 1000, 0.001)
  T.near(b.velocity[3], -9.8, 1e-9)
  T.near(b.position[3], 100 - 0.5 * 9.8, 0.01)  -- semi-implicit Euler: O(dt) error
end)

T.test('no gravity unless enabled', function()
  local b = unit_body{position = vec3.new{0, 0, 100}}
  steps(b, 100, 0.01)
  T.vnear(b.position, {0, 0, 100})
end)

T.test('constant force: F = m a', function()
  local b = unit_body()
  steps(b, 1000, 0.001, function(b) b.force:set(2.5, 0, 0) end)
  T.vnear(b.velocity, {1, 0, 0}, 1e-9)
end)

T.test('force and torque are cleared after update', function()
  local b = unit_body()
  b.force:set(1, 2, 3); b.torque:set(1, 2, 3)
  b:update(0.01)
  T.vnear(b.force, {0, 0, 0})
  T.vnear(b.torque, {0, 0, 0})
end)

T.test('fixed body does not move', function()
  local b = unit_body{fixed = true, gravity = true, velocity = vec3.new{1, 0, 0}}
  steps(b, 10, 0.1, function(b) b.force:set(5, 5, 5); b.torque:set(1, 1, 1) end)
  T.vnear(b.position, {0, 0, 0})
end)

T.test('fixed body: forces do not pile up', function()
  local b = unit_body{fixed = true}
  steps(b, 10, 0.1, function(b) b:add_forcew_at_pointd(vec3.new{5, 0, 0}, vec3.new{0, 1, 0}) end)
  T.vnear(b.force, {0, 0, 0})
  T.vnear(b.torque, {0, 0, 0})
  -- once released, it only feels the forces of the step
  b.fixed = false
  b:add_forcew_at_pointd(vec3.new{2.5, 0, 0})
  b:update(1)
  T.vnear(b.velocity, {1, 0, 0}, 1e-12)
end)

T.test('inv_mass_at_pointd: 1/m + (r x d)^2 / I', function()
  local b = unit_body()  -- m = 2.5, I = 1
  T.near(b:inv_mass_at_pointd(vec3.new{0, 0, 0}, X), 1/2.5, 1e-12, 'at the centre')
  T.near(b:inv_mass_at_pointd(vec3.new{3, 0, 0}, X), 1/2.5, 1e-12, 'pushing along the lever')
  T.near(b:inv_mass_at_pointd(vec3.new{3, 0, 0}, vec3.new{0, 1, 0}), 1/2.5 + 9, 1e-12, 'across the lever')
  -- matches the point's response to a small impulse
  local p, d = vec3.new{1, 2, -0.5}, vec3.new{2, -1, 3}:normalize()
  local v = vec3.new()
  b = unit_body{orientation = quat.from_axis_angle(vec3.new{1, 1, 0}, 0.7)}
  -- (tiny, so the body hardly turns during the step)
  b:add_forcew_at_pointd(d * 1e-6, p)
  b:update(1)
  b:get_pointd_velocityw(p, v)
  T.rnear(v:dot(d) / 1e-6, b:inv_mass_at_pointd(p, d), 1e-6, 'acceleration per newton')
  T.eq(unit_body{fixed = true}:inv_mass_at_pointd(p, d), 0, 'fixed: infinite mass')
end)

-- stiff fluid forces ---------------------------------------------------------

local O = vec3.new{0, 0, 0}

T.test('fluid force alone: drag scaled by 1/(1 + dt R), lift by 1/max(1, dt R)', function()
  -- 10 N at the centre (m = 2.5), vanishing once the point gains 2 m/s along
  -- it: C = 5 N s/m, R = C/m = 2 /s
  local function step ( add, dt )
    local b = unit_body()
    add(b, X * 10, O, 2)
    T.vnear(b.force, {10, 0, 0}, 0, 'added as is until update')
    b:update(dt)
    return b.velocity[1] * 2.5 / dt  -- the force applied
  end
  T.near(step(rbody.add_dragw_at_pointd, 0.5), 10 / 2, 1e-12, 'drag, dt R = 1')
  T.near(step(rbody.add_dragw_at_pointd, 0.01), 10 / 1.02, 1e-12, 'drag, dt R = 0.02')
  T.near(step(rbody.add_liftw_at_pointd, 2), 10 / 4, 1e-12, 'lift, dt R = 4: just onto the reach')
  T.near(step(rbody.add_liftw_at_pointd, 0.25), 10, 1e-12, 'lift, dt R = 0.5: as is')
  T.near(step(function(b, F, p) b:add_dragw_at_pointd(F, p) end, 10), 10, 1e-12, 'no reach: as is')
end)

T.test('fluid forces that push each other\'s points add up, others keep their own', function()
  -- two lifts at the centre of the unit body, each alone at dt R = 2 (scaled
  -- by 1/2). Along one line each pushes the other's point as much as its own:
  -- each counts both (1/4), so together they reach just where one alone does.
  -- Across each other they do not, and each keeps its own.
  local function lifts ( d1, d2 )
    local b = unit_body()
    b:add_liftw_at_pointd(d1 * 10, O, 2)
    b:add_liftw_at_pointd(d2 * 10, O, 2)
    b:update(1)
    return b.velocity
  end
  T.vnear(lifts(X, X), {2, 0, 0}, 1e-12, 'along one line')
  T.vnear(lifts(X, vec3.new{0, 1, 0}), {2, 2, 0}, 1e-12, 'across each other')
  -- through rotation too: at opposite ends of a lever, pushed the same way,
  -- each one's push turns the body against the other's (K = 1/m - r^2/I)
  local b = unit_body()
  b:add_liftw_at_pointd(Z * 10, vec3.new{0.5, 0, 0}, 2)
  b:add_liftw_at_pointd(Z * 10, vec3.new{-0.5, 0, 0}, 2)
  local K, Kij = 1/2.5 + 0.25, math.abs(1/2.5 - 0.25)
  local k = 1 / (5 * (K + Kij))  -- dt = 1, C = 5
  b:update(1)
  T.rnear(b.velocity[3], k * 20 / 2.5, 1e-12, 'coupled through the body\'s rotation')
end)

T.test('fluid forces do not pile up, also on a fixed body', function()
  for _, fixed in ipairs{true, false} do
    local b = unit_body{fixed = fixed}
    steps(b, 3, 0.1, function(b) b:add_dragw_at_pointd(vec3.new{-1, 0, 0}, vec3.new{0, 1, 0}, 1) end)
    b.fixed = false
    local v, w = b.velocity:clone(), b.angular_velocity:clone()
    b:update(0.1) -- with no force
    T.vnear(b.velocity, v, 0, (fixed and 'fixed' or 'free') .. ': velocity')
    T.vnear(b.angular_velocity, w, 0, (fixed and 'fixed' or 'free') .. ': angular velocity')
  end
end)

T.test('constant torque: dw/dt = torque / I', function()
  local b = unit_body()
  steps(b, 1000, 0.001, function(b) b.torque:set(0, 0, 1) end)
  T.vnear(b.angular_velocity, {0, 0, 1}, 1e-9)
end)

T.test('orientation integrates angular velocity', function()
  local b = unit_body{angular_velocity = vec3.new{0, 0, math.pi/2}}
  steps(b, 10000, 0.0001)
  T.vnear(b.orientation:rotate_vec(X, vec3.new()), {0, 1, 0}, 1e-3, 'quarter turn about z in 1 s')
  T.near(b.orientation:norm(), 1, 1e-12)
end)

T.test('angular velocity is in body space', function()
  -- body rotated 90 deg about z: its x axis points along world y
  local b = unit_body{
    orientation = quat.from_axis_angle(Z, math.pi/2),
    angular_velocity = vec3.new{math.pi/2, 0, 0},
  }
  steps(b, 10000, 0.0001)
  -- quarter turn about body x = world y takes world z to world x
  T.vnear(b.orientation:rotate_vec(quat.from_axis_angle(Z, -math.pi/2):rotate_vec(Z, vec3.new()), vec3.new()),
    {1, 0, 0}, 1e-3)
end)

T.test('transform_direction dw and wd are inverses', function()
  local b = unit_body{orientation = quat.random()}
  for _ = 1, 10 do
    local v = random_vec()
    T.vnear(b:transform_direction_wd(b:transform_direction_dw(v)), v, 1e-12)
  end
end)

T.test('get_pointd_positionw', function()
  local b = unit_body{position = vec3.new{10, 0, 0}, orientation = quat.from_axis_angle(Z, math.pi/2)}
  T.vnear(b:get_pointd_positionw(vec3.new{1, 0, 0}), {10, 1, 0}, 1e-12)
end)

T.test('get_pointd_positionw accounts for the center of gravity', function()
  local e = inertia.element.from_elements{
    inertia.element.from_shape('solid_sphere', {radius = 0.1, mass = 1, placement = vec3.new{0, 0, 0}}),
    inertia.element.from_shape('solid_sphere', {radius = 0.1, mass = 1, placement = vec3.new{2, 0, 0}}),
  }
  -- position is the center of gravity, which is at design (1, 0, 0)
  local b = rbody.new{inertia = e, position = vec3.new{5, 5, 5}, orientation = quat.from_axis_angle(Z, math.pi)}
  T.vnear(b:get_pointd_positionw(vec3.new{1, 0, 0}), {5, 5, 5}, 1e-12, 'center of gravity')
  T.vnear(b:get_pointd_positionw(vec3.new{0, 0, 0}), {6, 5, 5}, 1e-12, 'design origin, rotated 180')
end)

T.test('get_pointd_velocityw = v + R (w x r)', function()
  local b = unit_body{velocity = vec3.new{1, 0, 0}, angular_velocity = vec3.new{0, 0, 1}}
  T.vnear(b:get_pointd_velocityw(vec3.new{1, 0, 0}), {1, 1, 0}, 1e-12)
  for _ = 1, 10 do
    b = unit_body{velocity = random_vec(), angular_velocity = random_vec(), orientation = quat.random()}
    local r = random_vec()
    local expected = b.velocity + b.orientation:rotate_vec(b.angular_velocity:cross(r), vec3.new())
    T.vnear(b:get_pointd_velocityw(r), expected, 1e-12)
  end
end)

T.test('add_forcew_at_pointd: world force, body torque', function()
  for _ = 1, 10 do
    local b = unit_body{orientation = quat.random()}
    local F, r = random_vec(), random_vec()
    b:add_forcew_at_pointd(F, r)
    T.vnear(b.force, F, 1e-12)
    -- torque in world space, then expressed in body space
    local rw = b:transform_direction_dw(r)
    T.vnear(b.torque, b:transform_direction_wd(rw:cross(F)), 1e-12)
  end
end)

T.test('add_forced_at_pointd: design force, body torque', function()
  local b = unit_body{orientation = quat.from_axis_angle(Z, math.pi/2)}
  b:add_forced_at_pointd(vec3.new{1, 0, 0}, vec3.new{0, 1, 0})
  T.vnear(b.force, {0, 1, 0}, 1e-12, 'body x is world y')
  T.vnear(b.torque, {0, 0, -1}, 1e-12, 'r x F in body space')
end)

T.test('torque-free rotation conserves world angular momentum', function()
  local e = inertia.element.from_shape('cuboid', {size = vec3.new{1, 2, 3}, mass = 1})
  local b = rbody.new{inertia = e, angular_velocity = vec3.new{0.3, 0.2, 2.0}}
  local function L ()
    return b:transform_direction_dw(e.tensor:dot_vec(b.angular_velocity, vec3.new()))
  end
  local L0 = L()
  steps(b, 20000, 0.0001)
  T.vnear(L(), L0, 0.01 * L0:norm())
end)
