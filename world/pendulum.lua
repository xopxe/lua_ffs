bodies = {
  IMPORT_BODY ('objects/tenis_ball.lua', {
      name = 'b1',
      position = V3{0,0,2},
      fixed = true,
    }
  ),
  IMPORT_BODY ('objects/tenis_ball.lua', {
      name = 'b2',
      position = V3{0.5,0,2},
      gravity = true,
    }
  ),
}

---[[
forces = {
  {
    class = 'forces.get_spring',
    params = {
      name = 'spring1',
      body1 = BODY_FROM_NAME'b1',
      body2 = BODY_FROM_NAME'b2',
      point1 = V3{0.0,0.0,0},
      point2 = V3{0.0,0.0,0.5},
      --fixed1 = true,
      K = 5,
      l0 = 0.5,
      drag = 0.01,
    },
  }
}

--]]


medium = {
  surface = {
    generator = 'flat',
    params = {h0=0},
  },
}

camera = {
  class = 'camera_fps',
  position = V3{0, -4, 0},
}

inertia_bbox_color = {1.0, 0.0, 0.0}
forces_bbox_color = {0.0, 1.0, 0.0}

-------------------------------------------------------------------
-- pendulum.data: x and z of the anchor and the ball, and the spring's length
init, write, close = DATA_FILE('pendulum', function()
  local b1, b2 = bodies.b1, bodies.b2
  return b1.position[1], b1.position[3], b2.position[1], b2.position[3],
    (b1.position-b2.position):norm()
end)
