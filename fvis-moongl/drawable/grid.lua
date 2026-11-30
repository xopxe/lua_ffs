-- Renders a square grid of lines on the horizontal plane at height z,
-- centred on the origin, in world coordinates.
-- conf: size (its side, m), spacing (between lines, m), z (m, default 0)
local gl = require("moongl")

return function( conf )
  local size, spacing = assert(conf.size), assert(conf.spacing)
  local n = math.max(1, math.floor(size/spacing + 0.5)) -- squares a side
  local half, z = size/2, conf.z or 0.0

  local vertices = {}
  local function add ( x, y )
    vertices[#vertices+1], vertices[#vertices+2], vertices[#vertices+3] = x, y, z
  end
  for i = 0, n do
    local c = -half + i*size/n
    add(c, -half); add(c, half) -- a line along y
    add(-half, c); add(half, c) -- a line along x
  end
  local count = #vertices/3

  local vao = gl.new_vertex_array()
  local vbo = gl.new_buffer('array')
  gl.bind_vertex_array(vao)
  gl.bind_buffer('array', vbo)
  gl.buffer_data('array', gl.pack('float', vertices), 'static draw')
  -- position attribute
  gl.vertex_attrib_pointer(0, 3, 'float', false, 3*gl.sizeof('float'), 0)
  gl.enable_vertex_attrib_array(0)
  gl.unbind_buffer('array')
  gl.unbind_vertex_array()

  return setmetatable({}, {
      __index = {
        draw = function(grid)
          gl.bind_vertex_array(vao)
          gl.draw_arrays('lines', 0, count)
          gl.unbind_vertex_array()
        end,
        delete = function(grid)
          if not vao then return end
          gl.delete_vertex_arrays(vao)
          gl.delete_buffers(vbo)
          vao, vbo = nil
        end,
      },
      __gc = function(grid) grid:delete() end,
    })
end
