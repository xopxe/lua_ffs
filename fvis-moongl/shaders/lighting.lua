-- the light and material uniforms the lit shaders share (see their .frag)
local gl = require("moongl")

local M = {}

local function set3 ( loc, v )
  if v then gl.uniform(loc, 'float', v[1], v[2], v[3]) end
end

-- the locations of the light's and the material's uniforms in prog
M.locations = function ( prog )
  local function at ( name ) return gl.get_uniform_location(prog, name) end
  -- (moongl raises an error for a name the shader does not use)
  local has_alpha, alpha = pcall(at, "material.alpha")
  return {
    light = {
      direction = at("light.direction"),
      ambient = at("light.ambient"),
      diffuse = at("light.diffuse"),
      specular = at("light.specular"),
    },
    material = {
      ambient = at("material.ambient"),
      diffuse = at("material.diffuse"),
      specular = at("material.specular"),
      shininess = at("material.shininess"),
      alpha = has_alpha and alpha or -1, -- -1: a shader without it
    },
  }
end

-- sets the world's light, at loc (its part of locations), what it gives of it
M.set_light = function ( loc, light )
  set3(loc.direction, light.direction)
  set3(loc.ambient, light.ambient)
  set3(loc.diffuse, light.diffuse)
  set3(loc.specular, light.specular)
end

-- sets a model's material, at loc (its part of locations), what it gives of
-- it; alpha is 1 (opaque) if not given
M.set_material = function ( loc, material )
  set3(loc.ambient, material.ambient)
  set3(loc.diffuse, material.diffuse)
  set3(loc.specular, material.specular)
  if material.shininess then gl.uniform(loc.shininess, 'float', material.shininess) end
  if loc.alpha >= 0 then gl.uniform(loc.alpha, 'float', material.alpha or 1.0) end
end

return M
