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

-- the ground, drawn flat
surface_shader = {
  parameters = {
    ambient = {0.1, 0.15, 0.05},
    diffuse = {0.3, 0.5, 0.2},
    specular = {0.0, 0.0, 0.0},
    shininess = 1.0,
    area = {{-1000, -1000}, {1000, 1000}},
    side_count = 2,
  },
  drawable = 'fvis-moongl.drawable.ocean_cpu',
  class = 'uniform',
}

-- the balloon has no model (one is drawn at the body's centre of mass, well
-- below the envelope), so its envelope and payload show as boxes
inertia_bbox_color = {1.0, 0.0, 0.0}

-- far enough, and looking up enough, to keep the whole climb in view: the
-- envelope rises from z = 25 to about 160 in a minute, drifting some 30 m
-- downwind
camera = {
  class = 'camera_fps',
  position = V3{15, -220, 10},
  pitch = L.math.rad(17),
  far = 3000.0,
}

-- a high sun (direction: towards the light)
light = {
  direction = {-0.3, -0.5, 1.0},
  diffuse = {1.0, 1.0, 1.0},
  ambient = {0.3, 0.3, 0.3},
  specular = {1.0, 1.0, 1.0},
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
