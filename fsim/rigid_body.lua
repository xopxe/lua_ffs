--https://www.jakobmaier.at/posts/flight-simulation/
local M = {}

local g_accel = -9.8 --m/sec^2
local g_index = 3 --z

local vec3 = require 'fsim.vec3'
local mat3 = require 'fsim.mat3'
local quat = require 'fsim.quaternion'
local inertia = require 'fsim.inertia'

M.__index = M

local body_coord = vec3.new{0.0,0.0,0.0} --temporal

-- transform direction from body space to world space
M.transform_direction_dw = function ( b, direction, out )
  out = out or vec3.new()
  return b.orientation:rotate_vec( direction, out )
end

-- transform direction from world space to body space
M.transform_direction_wd = function ( b, direction, out )
  out = out or vec3.new()
  return b.orientation:inverse():rotate_vec( direction, out )
end

-- get velocity of design point in world space
local velocityrotd, velocityrotw = vec3.new{0.0,0.0,0.0}, vec3.new{0.0,0.0,0.0} --temp
M.get_pointd_velocityw = function ( b, point, out )
  out = out or vec3.new()
  point:add(b.inertia.offset, body_coord)
  b.velocity:clone(out)
  b.angular_velocity:cross(body_coord, velocityrotd)
  b:transform_direction_dw( velocityrotd, velocityrotw )
  out:add( velocityrotw, out)
  return out
end

--[[
-- get velocity due to rotation of design point in world space
M.get_point_d_velocity_w = function ( b, point, out )
  out = out or vec3.new()
  b.velocity:clone(out)
  out:add( b:transform_direction_bw( b.angular_velocity:cross(point+b.inertia.offset) ), out)
  return out
end

-- get velocity due to rotation of relative point in body space
M.get_point_d_velocity_from_angular_b = function ( b, point, out )
  out = out or vec3.new()
  b.angular_velocity:cross(point+b.inertia.offset, out)
  return out
end

-- get velocity of design point in body space
M.get_point_d_velocity_b = function ( b, point, out )
  out = out or vec3.new()
  out = b:transform_direction_wd( b.velocity, out )
  out = out:add( b:get_point_d_velocity_from_angular(point+b.inertia.offset), out )
  return out
end

-- get velocity in design space
M.get_point_velocity_d = function ( b, point, out )  -- FIXME
  out = out or vec3.new()
  out = b:transform_direction_wd( b.velocity, out )
  return out
end
--]]

-- get world coordinates
M.get_pointd_positionw = function ( b, point, out )
  out = out or vec3.new()
  point:add(b.inertia.offset, body_coord)
  b:transform_direction_dw( body_coord, out ) 
  out:add(b.position, out)
  return out
end

-- force and point vectors are in design space
M.add_forced_at_pointd = function ( b, force, point )
  b.force:add( b:transform_direction_dw( force ), b.force )
  if point then 
    point:add(b.inertia.offset, body_coord)
    b.torque:add( vec3.cross( body_coord, force), b.torque )
  end
end

-- force vector in world space, point vector in design space
local forced = vec3.new{0.0,0.0,0.0} --temp
local torqued = vec3.new{0.0,0.0,0.0} --temp
M.add_forcew_at_pointd = function ( b, force, point )
  b.force:add( force, b.force )
  if point then
    point:add(b.inertia.offset, body_coord)
    b:transform_direction_wd(force, forced)
    vec3.cross( body_coord, forced, torqued)
    b.torque:add( torqued, b.torque )
  end
end

-- Fluid forces are stiff: in water, or on a light body, one explicit step can
-- push a point past where the force on it vanishes, so the next step pushes
-- back as hard or harder, and the simulation diverges (e.g. a plane hitting
-- the sea). So each fluid force F comes with its reach u: how much its point's
-- velocity along F must change for F to vanish (for drag, the point's speed
-- through the fluid), and pushes like a damper C = |F|/u. Fluid forces are
-- added to force and torque as they come, and update scales each one:
-- * drag, which slows a point down, by 1/(1 + dt*R): the linearly implicit
--   Euler step of quadratic drag, which never more than stops the point, and
--   is ~1 when the step resolves the force
-- * lift, which turns the flow at a point towards an angle with no lift, by
--   1/max(1, dt*R): as is, unless the step would turn the flow past it
-- with R = sum over the body's fluid forces j of sqrt(C*Cj)*|Kj|, Kj the
-- change of the point's velocity along F per unit impulse of force j (along
-- it, at its point). Alone, R = C*K is 1 over the time F would take to get its
-- point there. Forces that move each other's points add up (two halves of a
-- wing act as the whole), so no combination of them overshoots either: diag(R)
-- dominates the matrix of sqrt(Ci*Cj)*Kij. Forces that barely move each
-- other's points (as a plane's wing and tail) keep about their own.
local function add_stiff ( b, force, point, reach, lift )
  local stiff = b.stiff
  local n = stiff.n + 1
  local e = stiff[n]
  if not e then
    e = { fw = vec3.new{0.0,0.0,0.0}, fd = vec3.new{0.0,0.0,0.0}, r = vec3.new{0.0,0.0,0.0},
      dir = vec3.new{0.0,0.0,0.0}, rxd = vec3.new{0.0,0.0,0.0}, irxd = vec3.new{0.0,0.0,0.0} }
    stiff[n] = e
  end
  stiff.n = n
  force:clone( e.fw )
  point:add( b.inertia.offset, e.r )
  b:transform_direction_wd( force, e.fd )
  e.C = math.sqrt(e.fd:norm_sq()) / (reach or math.huge)
  e.lift = lift
  b.force:add( force, b.force )
  vec3.cross( e.r, e.fd, torqued )
  b.torque:add( torqued, b.torque )
end

-- scales the fluid forces, already in force and torque, as above
local function limit_stiff ( b, dt )
  local stiff = b.stiff
  local n = stiff.n
  stiff.n = 0
  if b.fixed or n == 0 then return end
  local inv_mass, inv_tensor = 1.0/b.inertia.mass, b.inertia.tensor.inverse
  for i = 1, n do
    local e = stiff[i]
    local Fn = math.sqrt(e.fd:norm_sq())
    if Fn > 0.0 then e.fd:div_scalar( Fn, e.dir ) else e.dir:set(0.0, 0.0, 0.0) end
    vec3.cross( e.r, e.dir, e.rxd )
    inv_tensor:dot_vec( e.rxd, e.irxd )
    e.sqrtC = math.sqrt(e.C)
    e.R = 0.0
  end
  -- R, a pair at a time (Kij = Kji)
  for i = 1, n do
    local ei = stiff[i]
    if ei.C > 0.0 then
      local d, rxd = ei.dir, ei.rxd
      for j = i, n do
        local ej = stiff[j]
        if ej.C > 0.0 then
          local dj, irxdj = ej.dir, ej.irxd
          local K = (d[1]*dj[1] + d[2]*dj[2] + d[3]*dj[3])*inv_mass
            + rxd[1]*irxdj[1] + rxd[2]*irxdj[2] + rxd[3]*irxdj[3]
          local x = ei.sqrtC*ej.sqrtC*math.abs(K)
          ei.R = ei.R + x
          if j ~= i then ej.R = ej.R + x end
        end
      end
    end
  end
  for i = 1, n do
    local e = stiff[i]
    local k
    if e.lift then k = 1.0/math.max(1.0, dt*e.R) else k = 1.0/(1.0 + dt*e.R) end
    if k ~= 1.0 then
      b.force:add_scaled( e.fw, k-1.0, b.force )
      vec3.cross( e.r, e.fd, torqued )
      b.torque:add_scaled( torqued, k-1.0, b.torque )
    end
  end
end

-- drag force in world space, point in design space, reach as above: > 0, or
-- nil when no push along the force makes it vanish
M.add_dragw_at_pointd = function ( b, force, point, reach )
  add_stiff( b, force, point, reach, false )
end

-- lift force in world space, point in design space, reach as above
M.add_liftw_at_pointd = function ( b, force, point, reach )
  add_stiff( b, force, point, reach, true )
end

M.apply_forces = function ( b, now )
  for i=1, #b.forces do
    b.forces[i].apply( now )
  end
end

-- inverse of the body's effective mass at a design point, along a unit world
-- direction: the acceleration of the point along dirw per newton pushing it
-- along dirw, from translation and rotation. 0 for a fixed body.
local dird, rxd, irxd = vec3.new{0.0,0.0,0.0}, vec3.new{0.0,0.0,0.0}, vec3.new{0.0,0.0,0.0} --temp
M.inv_mass_at_pointd = function ( b, point, dirw )
  if b.fixed then return 0.0 end
  point:add(b.inertia.offset, body_coord)
  b:transform_direction_wd(dirw, dird)
  vec3.cross(body_coord, dird, rxd)
  b.inertia.tensor.inverse:dot_vec(rxd, irxd)
  return 1.0/b.inertia.mass + rxd:dot(irxd)
end

M.new = function ( b )
  assert(b.inertia)
  --b.offset = assert(b.inertia.offset)
  --b.mass = assert(b.inertia.mass)
  
  b.force = b.force or vec3.new{0.0,0.0,0.0} -- world space
  b.torque = b.torque or vec3.new{0.0,0.0,0.0} -- body space

  b.position = b.position or vec3.new{0.0,0.0,0.0} -- world space (m)
  b.orientation = b.orientation or quat.new() -- world space
  b.velocity = b.velocity or vec3.new{0.0,0.0,0.0} -- world space (m/sec)
  b.accel = b.accel or vec3.new{0.0,0.0,0.0} -- world space (m/sec^2)
  b.angular_velocity = b.angular_velocity or vec3.new{0.0,0.0,0.0} -- body space, (rad/second)

  b.stiff = { n = 0 } -- this step's fluid forces, see add_stiff

  setmetatable( b, M )
  return b
end

local rtemp = vec3.new{0.0,0.0,0.0} --temporal
M.update = function ( b, dt )
  limit_stiff( b, dt )
  if b.fixed then
    -- forces on a fixed body are ignored, but must not pile up
    b.force:set(0,0,0)
    b.torque:set(0,0,0)
    return
  end

  -- integrate position
  b.force:clone( b.accel )
  b.accel:div_scalar( b.inertia.mass, b.accel )
  if b.gravity then b.accel[g_index] = b.accel[g_index] + g_accel end

  b.velocity:add_scaled( b.accel, dt, b.velocity )
  b.position:add_scaled( b.velocity, dt, b.position )

  -- integrate orientation
  -- angvel +=  inviner* (torque - cross(angvel, iner*angvel)) * dt
  local angular_incr = b.inertia.tensor.inverse:dot_vec(
    b.torque - vec3.cross( b.angular_velocity, b.inertia.tensor:dot_vec(b.angular_velocity) )) --FIXME allocs
  b.angular_velocity:add_scaled( angular_incr, dt, b.angular_velocity )

  -- orient += (orient * quat(angvel, 0))*0.5dt
  local q_angvel = quat.new{b.angular_velocity[1], b.angular_velocity[2], b.angular_velocity[3], 0}
  b.orientation:mul(q_angvel, rtemp)
  b.orientation:add_scaled( rtemp, 0.5*dt, b.orientation)

  b.orientation:normalize( b.orientation );

  b.force:set(0,0,0)
  b.torque:set(0,0,0)
end


return M