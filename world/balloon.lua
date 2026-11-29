bodies = {
  IMPORT_BODY ('objects/balloon_ax-8.lua', {
      name = 'b',
      position = V3{0,0,10},
      gravity = true,
    }
  ),
}

forces = {
}


medium = {
  surface = {
    generator = 'flat',
    params = {h0=0},
  },
  atmosphere = {
    current = V3{0.5, 0.0, 0.0},
  }
}

-------------------------------------------------------------------
local L = L
local UP = V3{0,0,1}
local up_body = V3{0,0,0}

-- balloon.data: x, z, vx, vz, and how far it leans (deg)
init, write, close = DATA_FILE('balloon', function()
  local b = bodies.b
  return b.position[1], b.position[3], b.velocity[1], b.velocity[3],
    L.math.deg(b.orientation:rotate_vec(UP, up_body):angle(UP))
end)
