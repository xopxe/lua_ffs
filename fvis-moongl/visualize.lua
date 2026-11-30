local M = {}

local gl = require("moongl")
local glfw = require("moonglfw")
local mi = require("moonimage")
local glmath = require("moonglmath")
local new_cube = require("fvis-moongl.drawable.cube")
local new_bbox = require("fvis-moongl.drawable.bbox")
local new_sphere = require("fvis-moongl.drawable.sphere")
local new_grid = require("fvis-moongl.drawable.grid")
local new_texture = require("fvis-moongl.common.texture")

M.get_time = glfw.get_time

-- A few shortcuts:
local vec3 = glmath.vec3
local rotate, translate, scale = glmath.rotate, glmath.translate, glmath.scale
local clamp = glmath.clamp
local perspective, look_at = glmath.perspective, glmath.look_at
local rad, sin, cos, sqrt = math.rad, math.sin, math.cos, math.sqrt

local function vec3_from_world( v )
  return vec3(v[1], v[3], -v[2])
end

-- a point, in design and world coordinates (fsim vectors)
local fvec3 = require("fsim.vec3")
local pointd, pointw = fvec3.new{0.0, 0.0, 0.0}, fvec3.new{0.0, 0.0, 0.0}
local ORIGIN = {0.0, 0.0, 0.0}

-- the model matrix that draws a shape at the point p of body (in design
-- coordinates: a model's placement, a bounding box's centre), turned with the
-- body and scaled by scl
local function model_matrix ( body, p, scl )
  pointd:set(p[1], p[2], p[3])
  -- design to world: shifts by the centre of gravity and rotates with the body
  body:get_pointd_positionw(pointd, pointw)
  local o = body.orientation
  local rot = glmath.quat(o[4], o[1], o[2], o[3]):mat4()
  return translate(vec3(pointw[1], pointw[2], pointw[3])) * rot * scale(scl[1], scl[2], scl[3])
end

local SCR_WIDTH, SCR_HEIGHT = 800, 600

-- for bodies with a model but no shader
local DEFAULT_SHADER = {
  class = 'uniform',
  parameters = {
    ambient = {0.3, 0.3, 0.3},
    diffuse = {0.6, 0.6, 0.6},
    specular = {0.2, 0.2, 0.2},
    shininess = 32.0,
  },
}

-- stuff to be initted
local window 
local texture1
local last_frame_time
--local prog
--local loc
local shapes
local shaders

local world, camera
local followed_at -- where the body the camera follows was at the last frame

-- camera:
local last_x, last_y = SCR_WIDTH/2, SCR_HEIGHT/2 -- initially at the center
local first_mouse = true
local sensitivity = 0.1 -- change this value to your liking

M.init = function ( conf )
  M.conf = conf or {}
  M.conf.window_title = M.conf.window_title or "Lua_FSIM"
  world = assert(conf.world)

  -- all shaders need a light; use a default when the world does not set one
  world.light = world.light or {
    direction = {0.0, 10.0, 2.0},
    diffuse = {1.0, 1.0, 1.0},
    ambient = {0.3, 0.3, 0.3},
    specular = {1.0, 1.0, 1.0},
  }

  do
    local camera_conf = world.camera or {}
    local class = camera_conf.class or 'camera_fps'

    --[[
    local pos = camera_conf.pos --or {0.0, -20.0, 0.0}
    local front = camera_conf.front
    local yaw, pitch = camera_conf.yaw, camera_conf.pitch
    local up = camera_conf.up
    if up then up = vec3(up[1], up[2], up[3]):normalize() end
    --]]

    local camera_class = require("fvis-moongl.common."..class)
    camera = camera_class.init(camera_conf) --(vec3(pos[1], pos[2], pos[3]), up, yaw, pitch)
    world.camera = camera

    -- follow: the name of a body the camera moves along with
    if camera.follow then
      local body = assert(world.bodies[camera.follow],
        'the camera follows no body named ' .. tostring(camera.follow))
      local p = body.position
      followed_at = vec3(p[1], p[2], p[3])
    end

    world.transforms = {
      view = camera:view(),
      projection = perspective(rad(camera.zoom), SCR_WIDTH/SCR_HEIGHT, 
        camera.near, camera.far),
    }
  end

-- glfw inits and window creation ---------------------------------------------
  if glfw.get_platform and glfw.get_platform() == 'wayland' then
    assert(glfw.platform_supported('x11'),
      "MoonGL requires GLX; run the visualizer with XWayland available")
    glfw.init_hint('platform', 'x11')
    glfw.init()
  end
  glfw.version_hint(3, 3, 'core')
  window = glfw.create_window(SCR_WIDTH, SCR_HEIGHT, M.conf.window_title)
  glfw.make_context_current(window)
  gl.init() -- this loads all OpenGL function pointers

  shaders = {
    texture = require('fvis-moongl.shaders.texture'),
    uniform = require('fvis-moongl.shaders.uniform'),
    bbox = require('fvis-moongl.shaders.bbox'),
    --ocean = require('fvis-moongl.shaders.ocean_'..world.medium.surface.generator),
    --ocean = require('fvis-moongl.shaders.'..world.surface_shader.class),
  }
  if world.surface_shader then
    shaders.ocean = require('fvis-moongl.shaders.'..world.surface_shader.class)
  end


  shapes = {
    cube = new_cube(),
    bbox = new_bbox(),
    sphere = new_sphere(),
    --ocean = require(world.surface_shader.drawable)(),
  }
  -- grid: lines on a horizontal plane, to see bodies move over it (see
  -- drawable/grid.lua for its size, spacing and z; color as the boxes')
  if world.grid then
    shapes.grid = new_grid(world.grid)
  end
  if world.surface_shader then
    shapes.ocean = require(world.surface_shader.drawable)(world)
  end

  glfw.set_framebuffer_size_callback(window, function (window, w, h)
      gl.viewport(0, 0, w, h)
      SCR_WIDTH, SCR_HEIGHT = w, h
    end)

  glfw.set_cursor_pos_callback(window, function(window, xpos, ypos)
      -- whenever the mouse moves, this callback is called
      if first_mouse then
        last_x, last_y = xpos, ypos
        first_mouse = false
      end
      local xoffset = xpos - last_x
      local yoffset = last_y - ypos -- reversed since y-coordinates go from bottom to top
      last_x, last_y = xpos, ypos
      camera:process_mouse(xoffset, yoffset, true)
    end)

  glfw.set_scroll_callback(window, function(window, xoffset, yoffset)
      -- whenever the mouse scroll wheel scrolls, this callback is called
      camera:process_scroll(yoffset)
    end)

  -- tell GLFW to capture our mouse:
  glfw.set_input_mode(window, 'cursor', 'disabled')

  -- configure global opengl state
  gl.enable('depth test')
  --gl.enable('cull face')
  --gl.polygon_mode('front and back', 'line')

  gl.enable('blend')
  gl.blend_func('src alpha', 'one minus src alpha')


  last_frame_time = glfw.get_time()

end

local function keypressed(x) return glfw.get_key(window, x)=='press' end

--[[
local light = {
  light_color = {1.0,1.0,1.0},
  light_dir = {1/sqrt(3), -1/sqrt(3), 1/sqrt(3)},
  ambient_strength = 0.2,
}
--]]

M.display = function ( w )

  -- render
  gl.clear_color(0.2, 0.3, 0.3, 1.0)
  gl.clear('color', 'depth')

  --w.light.position = w.camera.position

  if camera.follow then -- moves as far as the body did since the last frame
    local p = w.bodies[camera.follow].position
    local at = vec3(p[1], p[2], p[3])
    camera.position = camera.position + (at - followed_at)
    followed_at = at
  end

  w.transforms.view = camera:view()
  w.transforms.projection = perspective(rad(camera.zoom), SCR_WIDTH/SCR_HEIGHT, 
    camera.near, camera.far)

  -- bodies with a model, grouped by shader
  local bshaders = {}

  for ib=1, #w.bodies do
    local body = w.bodies[ib]
    if body.model then
      local shader_class = (body.shader or DEFAULT_SHADER).class
      bshaders[shader_class] = bshaders[shader_class] or {}
      bshaders[shader_class][#bshaders[shader_class]+1] = body
    end
  end

  for shader_class, blist in pairs(bshaders) do
    shaders[shader_class].prepare_scene( w, SCR_WIDTH, SCR_HEIGHT )
    for ib=1, #blist do
      local body = blist[ib]
      local params = body.model.params
      -- placement: where the model's centre goes, in design coordinates
      local model = model_matrix(body, params.placement or ORIGIN, params.scale or {1.0})

      shaders[shader_class].prepare_model( model, (body.shader or DEFAULT_SHADER).parameters )
      shapes[body.model.class]:draw()
    end
  end

  -- bounding boxes for inertia elements and forces, defined in design space
  local function draw_bbox_body ( body, element, color )
    local model = model_matrix(body, element.bbox.center, assert(element.bbox.scale))
    shaders['bbox'].prepare_model( model, color )
    shapes['bbox']:draw()
  end
  if world.inertia_bbox_color or world.forces_bbox_color then 
    shaders['bbox'].prepare_scene(w, SCR_WIDTH, SCR_HEIGHT ) 
    --body anchored boxes
    for ib=1, #w.bodies do
      local body = w.bodies[ib]
      if world.inertia_bbox_color then
        draw_bbox_body(body, body.inertia, world.inertia_bbox_color)
        local elements = body.inertia.elements
        if elements then
          for i = 1, #elements do
            draw_bbox_body(body, elements[i], world.inertia_bbox_color)
          end
        end
      end
      if world.forces_bbox_color then 
        for fi = 1, #body.forces do
          local force = body.forces[fi]
          if force.bbox then
            draw_bbox_body(body, force, world.forces_bbox_color)
          end
        end
      end
    end
  end


  if world.grid then
    shaders['bbox'].prepare_scene(w, SCR_WIDTH, SCR_HEIGHT )
    shaders['bbox'].prepare_model( glmath.mat4(), world.grid.color )
    shapes.grid:draw()
  end

-- ocean
  if w.surface_shader then
    local model = glmath.mat4()
    local class = w.surface_shader.class
    shaders['ocean'].prepare_scene(w, SCR_WIDTH, SCR_HEIGHT )
    shaders['ocean'].prepare_model( model, w.surface_shader.parameters)
    shapes.ocean:draw()
  end


-- swap buffers and poll IO events
  glfw.swap_buffers(window)
end

M.poll = function ()
  if glfw.window_should_close(window) then return end

  glfw.poll_events()
  local t = glfw.get_time()
  local dt = t - last_frame_time
  last_frame_time = t

  -- process input
  if keypressed('escape') then glfw.set_window_should_close(window, true) end
  local cam_speed = 2.5*dt
  -- camera movement controlled either by WASD keys or arrow keys:
  if keypressed('w') or keypressed('up') then camera:process_keyboard('forward', dt) end
  if keypressed('a') or keypressed('left') then camera:process_keyboard('left', dt) end
  if keypressed('s') or keypressed('down') then camera:process_keyboard('backward', dt) end
  if keypressed('d') or keypressed('right') then camera:process_keyboard('right', dt) end
  if keypressed('q') then camera:process_keyboard('up', dt) end
  if keypressed('z') then camera:process_keyboard('down', dt) end
end

-- sleeps for up to timeout seconds, waking early to handle window events
M.wait = function ( timeout )
  if timeout > 0 then glfw.wait_events_timeout(timeout) end
end

M.should_close = function ()
  return glfw.window_should_close(window)
end

M.close = function ()
  -- optional: de-allocate all resources once they've outlived their purpose:
  for _, shape in pairs(shapes) do
    shape:delete()
  end
  for _, shader in pairs(shaders) do
    shader.delete()
  end
end

return M
