bodies = {
  IMPORT_BODY ('objects/avion.lua', {
      name = 'avion',
      position = V3{0,0,200},
      velocity = V3{10,0,0},
      --gravity = false,
    }
  ),
}

--TODO
medium = {
  surface = {
    generator = 'flat',
    params = {h0=0},
  },
}

-- the sea, drawn flat; see-through, to show the plane once it sinks
surface_shader = {
  parameters = {
    ambient = {0.0, 0.05, 0.1},
    diffuse = {0.1, 0.3, 0.5},
    specular = {0.3, 0.3, 0.3},
    shininess = 32.0,
    alpha = 0.7,
    area = {{-5000, -5000}, {5000, 5000}},
    side_count = 2,
  },
  drawable = 'fvis-moongl.drawable.ocean_cpu',
  class = 'uniform',
}

-- lines on the sea, 25 m apart, to see the plane move over it; raised a
-- little above it (at z = 0), or the two fight over the depth far away and
-- the lines break up
grid = {
  size = 2000,
  spacing = 25,
  z = 0.5,
  color = {0.6, 0.8, 1.0},
}

-- the fuselage (the model is the wing)
inertia_bbox_color = {1.0, 0.0, 0.0}

-- behind the plane, to its left and above, and moving along with it: the
-- plane glides some 400 m before it reaches the sea, at about t = 20
camera = {
  class = 'camera_fps',
  follow = 'avion',
  position = V3{-25, -25, 210},
  yaw = L.math.rad(45),
  pitch = L.math.rad(-16),
  far = 10000.0,
}

-- a high sun (direction: towards the light)
light = {
  direction = {-0.3, -0.5, 1.0},
  diffuse = {1.0, 1.0, 1.0},
  ambient = {0.3, 0.3, 0.3},
  specular = {1.0, 1.0, 1.0},
}


-------------------------------------------------------------------
-- wing.data: x, z, vx, vz, and the wing's angle of attack (rad)
init, write, close = DATA_FILE('wing', function()
  local a = bodies.avion
  --local eu = a.orientation:to_euler()
  --print(WORLD.now, L.math.deg(eu[1]),L.math.deg(eu[2]),L.math.deg(eu[3]))
  return a.position[1], a.position[3], a.velocity[1], a.velocity[3], a.forces.wing.aoa
end)
