local M = {}

local gl = require("moongl")
local new_texture = require("fvis-moongl.common.texture")
local lighting = require("fvis-moongl.shaders.lighting")

-- build, compile, and link our shader program ---------------------------------
local prog, vsh, fsh = gl.make_program({vertex="fvis-moongl/shaders/texture.vert",
    fragment="fvis-moongl/shaders/texture.frag"})
gl.delete_shaders(vsh, fsh)

-- load and create the texture ------------------------------------------------
local texture1 = new_texture("fvis-moongl/resources/textures/wood.png")

-- the locations of its uniforms
local loc = lighting.locations(prog)
loc.model = gl.get_uniform_location(prog, "model")
loc.view  = gl.get_uniform_location(prog, "view")
loc.projection = gl.get_uniform_location(prog, "projection")
loc.view_pos = gl.get_uniform_location(prog, "viewPos")
loc.texture1 = gl.get_uniform_location(prog, "texture1")

M.prepare_scene = function( world, SCR_WIDTH, SCR_HEIGHT )
  local light = assert(world.light)
  local camera = assert(world.camera)

  -- bind textures on corresponding texture units, and draw
  gl.active_texture(0)
  gl.bind_texture('2d', texture1)

  gl.use_program(prog)
  gl.uniformi(loc.texture1, 0)

  -- camera/view transformation
  gl.uniform_matrix4f(loc.view, true, world.transforms.view)
  -- projection transform (in this example it may change at every frame):
  gl.uniform_matrix4f(loc.projection, true, world.transforms.projection)
  gl.uniformf(loc.view_pos, camera.position)

  lighting.set_light(loc.light, light)
end

M.prepare_model = function( model, material )
  gl.uniform_matrix4f(loc.model, true, model)
  if material then lighting.set_material(loc.material, material) end
end

M.delete = function ()
  gl.delete_program(prog)
end

return M
