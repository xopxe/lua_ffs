local M = {}

-- every force is in a medium, its world's, given as params.medium (the
-- loader sets it)

local vec3 = require 'fsim.vec3'

local g_accel = -9.8 --m/sec^2

local sin	= math.sin
local cos	= math.cos
local abs = math.abs
local sqrt = math.sqrt
local tan = math.tan
local atan2 = math.atan -- two-argument form, Lua 5.3+
local PI = math.pi
local EPS =  1e-8 --1e-16;

local function parabolic_interpolator(y1, x2,y2)
  local p = (y2-y1)/(x2^2)
  return function (x)
    return y1+p*x*x
  end
end

-- Fluid forces are stiff, so they are added to their body with their reach:
-- how much their point's velocity along them must change for them to vanish,
-- and the body limits them (see fsim.rigid_body). For drag, the point's speed
-- through the fluid.

-- the angles of attack, in [-pi, pi), where a polar's lift changes sign:
-- found once, scanning the circle, then refined by bisection
local SCAN_STEPS = 720 -- every 0.5 deg
local function zero_lift_angles ( aero_data )
  local function Cl ( aoa ) return (aero_data.sample((aoa + PI) % (2*PI) - PI)) end
  local step = 2*PI/SCAN_STEPS
  -- start from an angle with lift, and go round back to it
  local a0
  for k = 0, SCAN_STEPS-1 do
    if Cl(-PI + k*step) ~= 0.0 then a0 = -PI + k*step break end
  end
  local zeros = {}
  if not a0 then return zeros end -- no lift anywhere
  local a, cla = a0, Cl(a0)
  for k = 1, SCAN_STEPS do
    local b = a0 + k*step
    local clb = Cl(b)
    if clb ~= 0.0 then
      if cla*clb < 0.0 then
        local lo, hi = a, b
        for _ = 1, 50 do
          local mid = 0.5*(lo + hi)
          if Cl(mid)*cla > 0.0 then lo = mid else hi = mid end
        end
        zeros[#zeros+1] = (0.5*(lo + hi) + PI) % (2*PI) - PI
      end
      a, cla = b, clb
    end
  end
  return zeros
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
  local medium = assert(s.medium, 'a force needs the medium it is in')
  --assert(s.surface)
  assert(s.body)
  s.radius = s.radius or 1
  s.placement = s.placement or vec3.new{0,0,0} -- in f.body design coordinates

  -- computation results
  local drag = vec3.new{0.0,0.0,0.0}
  local relvel = vec3.new{0.0,0.0,0.0}   -- relative velocity
  local pos = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local local_velocity = vec3.new{0.0,0.0,0.0}  -- of the placement point, in w coordinates

  local CD = 0.47  -- https://en.wikipedia.org/wiki/Drag_coefficient
  local area = PI * s.radius^2

  s.apply = function ( now )
    s.body:get_pointd_positionw(s.placement, pos)
    local surface_h = medium.surface.height(pos[1], pos[2], now)
    local localmedium
    if pos[3]-s.radius < surface_h then -- simplified, assume fully underwater
      --print ('W')
      localmedium = medium.ocean
    else -- simplified, assume fully airborne 
      --print ('A')
      localmedium = medium.atmosphere
    end

    -- velocity of the shape itself, including the body's rotation
    s.body:get_pointd_velocityw(s.placement, local_velocity)
    local_velocity:sub( localmedium.current, relvel )

    local ro = localmedium.density_pressure_temperature( pos )
    drag_force( ro, relvel, CD, area, drag )
    s.body:add_dragw_at_pointd( drag, s.placement, sqrt(relvel:norm_sq()) )
  end
  return s
end
M.drag_shape.projectile = function ( s ) --made up
  --s = s or {}
  local medium = assert(s.medium, 'a force needs the medium it is in')
  --assert(s.surface)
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
    local localmedium
    local surface_h = medium.surface.height(pos[1], pos[2], now)
    if pos[3] < surface_h then -- simplified, assume fully underwater 
      localmedium = medium.ocean
    else -- simplified, assume fully airborne 
      localmedium = medium.atmosphere
    end

    -- velocity of the shape itself, including the body's rotation
    s.body:get_pointd_velocityw(s.placement, local_velocity)
    local_velocity:sub( localmedium.current, relvel )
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

    local ro = localmedium.density_pressure_temperature( pos )
    drag_force( ro, relvel, Cd, area, drag )
    s.body:add_dragw_at_pointd( drag, s.placement, sqrt(relvel:norm_sq()) )

  end
  return s
end

M.foil = {}

-- sustentation + induced drag
M.foil.wing = function ( f )
  local medium = assert(f.medium, 'a force needs the medium it is in')
  --assert(f.surface)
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
  local zeros = zero_lift_angles(aero_data) -- so the polar must not change

  -- how far lift turns the flow before it vanishes. Lift turns the flow
  -- across the span, to lower angles of attack when positive and to higher
  -- ones when negative, so towards the nearest zero of the polar that way
  local function turn_to_zero ( aoa, Cl )
    local turn = math.huge
    for i = 1, #zeros do
      local d
      if Cl > 0.0 then d = (aoa - zeros[i]) % (2*PI) else d = (zeros[i] - aoa) % (2*PI) end
      if d < turn then turn = d end
    end
    return turn
  end

  -- computation results
  f.aoa = 0
  f.relvel = vec3.new{0.0,0.0,0.0}
  f.normalw = vec3.new{0.0,0.0,0.0}
  f.drag = vec3.new{0.0,0.0,0.0}
  f.lift = vec3.new{0.0,0.0,0.0}
  f.F = vec3.new{0.0,0.0,0.0} -- as computed: the body may scale it down
  local local_velocity = vec3.new{0.0,0.0,0.0}
  local pos = vec3.new{0.0,0.0,0.0}  -- in w coordinated
  local forwardw = vec3.new{0.0,0.0,0.0}
  local spanw = vec3.new{0.0,0.0,0.0}

  f.apply = function ( now )
    local lift, drag, relvel = f.lift, f.drag, f.relvel

    f.body:get_pointd_positionw(f.center_of_pressure, pos)

    local surface_h = medium.surface.height(pos[1], pos[2], now)
    local localmedium
    if pos[3] < surface_h then -- simplified, assume fully underwater 
      localmedium = medium.ocean
    else -- simplified, assume fully airborne 
      localmedium = medium.atmosphere
    end

    f.body:get_pointd_velocityw(f.center_of_pressure, local_velocity)
    local_velocity:sub( localmedium.current, relvel )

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

    local ro = localmedium.density_pressure_temperature( pos )

    local Cl, Cd, Cm = aero_data.sample( f.aoa )

    --TODO apply Cm

    local induced_drag = Cl*Cl / (PI*f.aspect_ratio*f.efficiency_factor)

    local speed = sqrt(relvel_norm_sq)
    local dynamic_pressure = 0.5 * relvel_norm_sq * ro * f.area
    local L = Cl*dynamic_pressure*f.lift_multiplier

    -- Lift is stiff too (in water, or on a light body): a step can push the
    -- wing across the flow past the zero-lift angle, the next step pushes
    -- back as hard, and the wing swings from side to side, step after step,
    -- pumping energy in. Its reach: the speed the point must gain along the
    -- lift to turn the flow onto that angle (it turns the flow's part across
    -- the span). Lift can never turn the flow 90 deg, so beyond that, none.
    local reach
    if L ~= 0.0 then
      local turn = turn_to_zero(f.aoa, Cl)
      if turn < 0.5*PI then
        reach = speed*sqrt(lift_norm_sq)*tan(turn)
        if reach <= 0.0 then L = 0.0 end -- right at a zero
      end
    end
    lift:mul_scalar(L, lift)
    drag:mul_scalar((Cd+induced_drag)*dynamic_pressure*f.drag_multiplier, drag)

    drag:add(lift, f.F)
    if L ~= 0.0 then f.body:add_liftw_at_pointd( lift, f.center_of_pressure, reach ) end
    f.body:add_dragw_at_pointd( drag, f.center_of_pressure, speed )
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
  local medium = assert(f.medium, 'a force needs the medium it is in')
  --assert(f.surface)
  assert(f.body)
  assert(f.radius)
  -- density of the sphere's contents whose mass is NOT already in the body's
  -- inertia (e.g. a balloon's hot air). Use 0 for a solid body.
  f.ro = f.ro or medium.atmosphere.ro0

  local vol = (4.0/3.0)*PI*f.radius^3

  f.placement = f.placement or vec3.new{0,0,0} -- in design coordinates

  -- computation results
  local pos = vec3.new{0.0,0.0,0.0} -- in w coordinated
  local flotation = vec3.new{0.0,0.0,0.0} -- in w coordinated
  -- used when cutting a surface: centre of buoyancy of the part on one side
  local offsetw = vec3.new{0.0,0.0,0.0} -- from the sphere's centre, in w coordinates
  local cgw = vec3.new{0.0,0.0,0.0} -- in w coordinates
  local cgd = vec3.new{0.0,0.0,0.0} -- in design coordinates

  -- the cut is horizontal, so the centre of buoyancy of each part lies
  -- straight above or below the sphere's centre in world space, whatever
  -- the body's orientation
  local function set_cg ( dz )
    offsetw:set(0.0, 0.0, dz)
    pos:add(offsetw, cgw)
    f.body:transform_direction_wd(offsetw, cgd)
    cgd:add(f.placement, cgd)
  end

  f.apply = function ( now )
    local function apply_buoyancy( ro_medium, vol, buoyancy_center )
      local fb = (f.ro-ro_medium) * vol * g_accel
      flotation:set(0.0, 0.0, fb)
      f.body:add_forcew_at_pointd( flotation, buoyancy_center )
    end

    f.body:get_pointd_positionw(f.placement, pos)
    local surface_h = medium.surface.height(pos[1], pos[2], now)

    if pos[3]+f.radius < surface_h then -- fully underwater
      local ro_sea = medium.ocean.density_pressure_temperature( pos )
      apply_buoyancy( ro_sea, vol, f.placement )
    elseif pos[3]-f.radius > surface_h then -- fully airborne
      local ro_atm = medium.atmosphere.density_pressure_temperature( pos )
      apply_buoyancy( ro_atm, vol, f.placement )
    else -- cuts surface
      -- https://mathworld.wolfram.com/SphericalCap.html
      -- TODO surface not horizontal
      local h = pos[3] + f.radius - surface_h -- height of the part above

      local vol_above = (1.0/3.0)*PI*h*h*(3*f.radius-h)
      set_cg( (3*(2*f.radius-h)^2)/(4*(3*f.radius-h)) )
      local ro_atm = medium.atmosphere.density_pressure_temperature( cgw )
      apply_buoyancy( ro_atm, vol_above, cgd )

      local vol_below = vol - vol_above
      -- mirrored from below
      local h2 = 2*f.radius - h
      set_cg( -(3*(2*f.radius-h2)^2)/(4*(3*f.radius-h2)) )
      local ro_sea = medium.ocean.density_pressure_temperature( cgw )
      apply_buoyancy( ro_sea, vol_below, cgd )
    end
  end

  return f
end


return M