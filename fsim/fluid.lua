local M = {}

-- Each fluid force is in one fluid, the atmosphere or the ocean of its world
-- (see fsim.medium), given as params.medium (the loader sets it from the
-- fluid's name), and acts only on what of it is in that fluid. A body in
-- both, such as a boat, has forces for each.

local vec3 = require 'fsim.vec3'

local g_accel = -9.8 --m/sec^2

local sin	= math.sin
local cos	= math.cos
local abs = math.abs
local sqrt = math.sqrt
local atan2 = math.atan -- two-argument form, Lua 5.3+
local PI = math.pi
local EPS =  1e-8 --1e-16;

local function fluid_of ( f )
  assert(f.medium and f.medium.depth, 'a fluid force needs its medium: the atmosphere or the ocean')
  return f.medium
end

-- the height of the part of a sphere of radius R in the fluid, its centre
-- depth into it: a cap, 0 if none of it is, 2R if all of it is
local function cap_in ( depth, R )
  local h = depth + R
  if h < 0.0 then return 0.0 end
  if h > 2*R then return 2*R end
  return h
end

local function parabolic_interpolator(y1, x2,y2)
  local p = (y2-y1)/(x2^2)
  return function (x)
    return y1+p*x*x
  end
end

local function drag_force ( ro, velocity, Cd, A, out )
  velocity:clone(out)
  local vrel_norm2 = out:norm_sq()
  if vrel_norm2 <= EPS then
    return out:set(0,0,0)
  end
  local f = -0.5 * ro * vrel_norm2 * Cd * A
  --print ('!', f, ro, vrel_norm2, Cd, A)
  out:mul_scalar( f/sqrt(vrel_norm2), out)
  return out
end

-- parasitic drag, no sustentation
M.drag_shape = {}

M.drag_shape.sphere = function ( s )
  --s = s or {}
  local medium = fluid_of(s)
  assert(s.body)
  s.radius = s.radius or 1
  s.placement = s.placement or vec3.new{0,0,0} -- in f.body design coordinates

  -- computation results
  local drag = vec3.new{0.0,0.0,0.0}
  local relvel = vec3.new{0.0,0.0,0.0}   -- relative velocity
  local pos = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local local_velocity = vec3.new{0.0,0.0,0.0}  -- of the placement point, in w coordinates

  local R = s.radius
  local CD = 0.47  -- https://en.wikipedia.org/wiki/Drag_coefficient
  local area = PI * R^2

  s.apply = function ( now )
    s.body:get_pointd_positionw(s.placement, pos)
    -- the part of the sphere in the fluid, by volume
    local h = cap_in(medium.depth(pos, now), R)
    if h == 0.0 then return end
    local part = h*h*(3*R - h) / (4*R^3)

    -- velocity of the shape itself, including the body's rotation
    s.body:get_pointd_velocityw(s.placement, local_velocity)
    local_velocity:sub( medium.current, relvel )

    local ro = medium.density_pressure_temperature( pos )
    drag_force( ro, relvel, CD, area*part, drag )
    s.body:add_forcew_at_pointd( drag, s.placement )
  end
  return s
end
M.drag_shape.projectile = function ( s ) --made up
  --s = s or {}
  local medium = fluid_of(s)
  assert(s.body)

  s.placement = s.placement or vec3.new{0,0,0} -- in design coordinates
  s.forward = s.forward or vec3.new{1,0,0} --in s.body coordinates

  s.length = s.length or 6
  s.width = s.width or 1
  s.width2 = s.width^2

  -- computation results
  local drag = vec3.new{0.0,0.0,0.0}
  local relvel = vec3.new{0.0,0.0,0.0}
  local pos = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local forwardw = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local local_velocity = vec3.new{0.0,0.0,0.0}  -- of the placement point, in w coordinates

  local Cd_min = 0.1
  local Cd_max = 1.5
  local stall_angle = math.rad(20)
  local cuadratic_cd = parabolic_interpolator(Cd_min, stall_angle, Cd_max )

  s.apply = function ( now )
    s.body:get_pointd_positionw(s.placement, pos)
    if medium.depth(pos, now) <= 0.0 then return end

    -- velocity of the shape itself, including the body's rotation
    s.body:get_pointd_velocityw(s.placement, local_velocity)
    local_velocity:sub( medium.current, relvel )
    if relvel:norm_sq() <= EPS then
      return
    end

    s.body:transform_direction_dw(s.forward, forwardw)
    -- angle between the flow and the axis, whichever end goes first: the
    -- shape is the same seen from either end
    local aoa = vec3.angle( relvel, forwardw )
    if aoa > 0.5*PI then aoa = PI - aoa end

    local Cd
    if aoa > stall_angle then
      Cd = Cd_max
    else
      -- CD=cuadratic betweem CD_min and CD_max
      Cd = cuadratic_cd( aoa )
    end

    --local A = interpolate between width^2 (at 0º) and length*width (at 90º)
    local area = abs(cos(aoa))*s.width2 + abs(sin(aoa) * s.length * s.width)

    local ro = medium.density_pressure_temperature( pos )
    drag_force( ro, relvel, Cd, area, drag )
    s.body:add_forcew_at_pointd( drag, s.placement )

  end
  return s
end

M.foil = {}

-- sustentation + induced drag
M.foil.wing = function ( f )
  local medium = fluid_of(f)
  assert(f.body)

  f.center_of_pressure = f.center_of_pressure or vec3.new{0,0,0} -- in f.body coordinates
  -- the wing's axes, in f.body coordinates: normal points to the side where
  -- lift goes in normal flight, forward along the chord to the leading edge
  f.normal = vec3.normalize(f.normal or vec3.new{0,0,1})
  f.forward = vec3.normalize(f.forward or vec3.new{1,0,0})
  assert(abs(vec3.dot(f.normal, f.forward)) < 1e-6, 'a wing\'s forward must be perpendicular to its normal')
  f.area = f.area or 1
  f.span = f.span or 1
  f.chord = f.chord or f.area / f.span
  f.aspect_ratio = f.span^2 / f.area
  f.lift_multiplier   = f.lift_multiplier or 1.0
  f.drag_multiplier   = f.drag_multiplier or 1.0
  f.efficiency_factor = f.efficiency_factor or 1.0

  -- polar module and its profile (each module has a default profile)
  f.aero_data = f.aero_data or 'polar_generator'
  local generator = require('fsim.'..f.aero_data)
  local aero_data = generator.get_aerodata(f.aero_data_params)

  -- computation results
  f.aoa = 0
  f.relvel = vec3.new{0.0,0.0,0.0}
  f.normalw = vec3.new{0.0,0.0,0.0}
  f.drag = vec3.new{0.0,0.0,0.0}
  f.lift = vec3.new{0.0,0.0,0.0}
  f.F = vec3.new{0.0,0.0,0.0}
  local local_velocity = vec3.new{0.0,0.0,0.0}
  local pos = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local forwardw = vec3.new{0.0,0.0,0.0}
  local spanw = vec3.new{0.0,0.0,0.0}

  f.apply = function ( now )
    local lift, drag, relvel = f.lift, f.drag, f.relvel

    f.body:get_pointd_positionw(f.center_of_pressure, pos)
    if medium.depth(pos, now) <= 0.0 then return end

    f.body:get_pointd_velocityw(f.center_of_pressure, local_velocity)
    local_velocity:sub( medium.current, relvel )

    local relvel_norm_sq = relvel:norm_sq()
    if relvel_norm_sq <= EPS then
      return
    end

    -- TODO deflect normal for control surfaces here
    f.body:transform_direction_dw(f.normal, f.normalw)
    f.body:transform_direction_dw(f.forward, forwardw)
    f.normalw:cross(forwardw, spanw)

    -- direction of the flow past the wing
    relvel:unm( drag )
    drag:div_scalar( sqrt(relvel_norm_sq), drag ) --normalize

    -- angle of attack over the whole circle, as the polars cover it: 0 with
    -- the flow along the chord from the leading edge, +-180 deg from the trailing
    -- edge, positive with the flow in the normal's direction
    f.aoa = atan2( drag:dot(f.normalw), -drag:dot(forwardw) )

    -- lift is perpendicular to the flow and to the span, with the polars'
    -- sign convention: towards the normal at aoa 0, away from it at +-180 deg
    spanw:cross(drag, lift)
    local lift_norm_sq = lift:norm_sq()
    if lift_norm_sq > EPS then
      lift:div_scalar( sqrt(lift_norm_sq), lift ) --normalize
    else
      lift:set(0.0, 0.0, 0.0) -- flow along the span: no lift
    end

    local ro = medium.density_pressure_temperature( pos )

    local Cl, Cd, Cm = aero_data.sample( f.aoa )

    --TODO apply Cm

    local induced_drag = Cl*Cl / (PI*f.aspect_ratio*f.efficiency_factor)

    local dynamic_pressure = 0.5 * relvel_norm_sq * ro * f.area
    lift:mul_scalar(Cl*dynamic_pressure*f.lift_multiplier, lift)
    drag:mul_scalar((Cd+induced_drag)*dynamic_pressure*f.drag_multiplier, drag)

    drag:add(lift, f.F)
    f.body:add_forcew_at_pointd( f.F, f.center_of_pressure )
  end
  return f
end

M.viscous = {}

M.viscous.sphere_rotation = function ( f )
  error('NYI')
  f.apply = function ( now )
    --torque = -8*PI*R³ * nu * angvel
    -- TODO apply torque in rigid_body
  end
end

M.floater = {}

M.floater.sphere = function ( f )
  local medium = fluid_of(f)
  assert(f.body)
  assert(f.radius)
  -- density of the sphere's contents whose mass is NOT already in the body's
  -- inertia (e.g. a balloon's hot air): 0, the default, for a solid body
  f.ro = f.ro or 0.0

  f.placement = f.placement or vec3.new{0,0,0} -- in design coordinates

  local R = f.radius

  -- computation results
  local pos = vec3.new{0.0,0.0,0.0} -- in w coordinated
  local flotation = vec3.new{0.0,0.0,0.0} -- in w coordinated
  local offsetw = vec3.new{0.0,0.0,0.0} -- from the sphere's centre, in w coordinates
  local cbw = vec3.new{0.0,0.0,0.0} -- centre of buoyancy, in w coordinates
  local cbd = vec3.new{0.0,0.0,0.0} -- centre of buoyancy, in design coordinates

  f.apply = function ( now )
    f.body:get_pointd_positionw(f.placement, pos)
    -- the part of the sphere in the fluid: a cap h high
    -- (https://mathworld.wolfram.com/SphericalCap.html)
    -- TODO surface not horizontal
    local h = cap_in(medium.depth(pos, now), R)
    if h == 0.0 then return end
    local vol = PI*h*h*(3*R - h) / 3

    -- the cut is horizontal, so the cap's centre of buoyancy lies straight
    -- towards the fluid's side from the sphere's centre, whatever the
    -- body's orientation (at the centre for the whole sphere)
    offsetw:set(0.0, 0.0, medium.side * 3*(2*R - h)^2 / (4*(3*R - h)))
    pos:add(offsetw, cbw)
    f.body:transform_direction_wd(offsetw, cbd)
    cbd:add(f.placement, cbd)

    local ro = medium.density_pressure_temperature( cbw )
    flotation:set(0.0, 0.0, (f.ro - ro) * vol * g_accel)
    f.body:add_forcew_at_pointd( flotation, cbd )
  end

  return f
end


return M
