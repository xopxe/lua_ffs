local M = {}

local gl = require("moongl")
local lighting = require("fvis-moongl.shaders.lighting")

-- build, compile, and link our shader program ---------------------------------
local prog, vsh, fsh = gl.make_program({vertex="fvis-moongl/shaders/uniform.vert",
    fragment="fvis-moongl/shaders/uniform.frag"})
gl.delete_shaders(vsh, fsh)

-- the locations of its uniforms
local loc = lighting.locations(prog)
loc.model = gl.get_uniform_location(prog, "model")
loc.view  = gl.get_uniform_location(prog, "view")
loc.projection = gl.get_uniform_location(prog, "projection")
loc.view_pos = gl.get_uniform_location(prog, "viewPos")

M.prepare_scene = function( world, SCR_WIDTH, SCR_HEIGHT )
  local light = assert(world.light)
  local camera = assert(world.camera)

  gl.use_program(prog)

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
