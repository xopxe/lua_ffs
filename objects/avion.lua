inertia = {
  {
    class = 'solid_cylinder',
    params={
      name = 'body',
      radius = 0.5,
      length = 4,
      mass = 100,
      placement = V3{0.0, 0.0, 0.0},
    }
  },
}

forces = {
  {
    class = 'fluid.drag_shape.projectile',
    params = {
      name = 'bodydrag',
      medium = 'atmosphere',
      width = 0.5,
      length = 4,
      forward = V3{1.0,0.0,0.0},
      placement = V3{3.5, 0.0, 0.0},
    }
  },
  { -- the fuselage in the sea, should the plane end there (the wings do not)
    class = 'fluid.drag_shape.projectile',
    params = {
      name = 'bodydrag_water',
      medium = 'ocean',
      width = 0.5,
      length = 4,
      forward = V3{1.0,0.0,0.0},
      placement = V3{3.5, 0.0, 0.0},
    }
  },
  {
    class = 'fluid.foil.wing',
    params = {
      name = 'wing',
      medium = 'atmosphere',
      
      aero_data = 'polar_generator', aero_data_params = 'SYMMETRICAL',
      --aero_data = 'polar_db', aero_data_params = 'AIRFOIL_PREP',
      
      center_of_pressure = V3{0.3, 0.0, 0.0},
      span = 20.0,
      area = 32,
    }
  },
  ---[[
  {
    class = 'fluid.foil.wing',
    params = {
      name = 'aileron',
      medium = 'atmosphere',
      
      aero_data = 'polar_generator', aero_data_params = 'SYMMETRICAL',
      --aero_data = 'polar_db', aero_data_params = 'AIRFOIL_PREP',
      
      center_of_pressure = V3{-6, 0.0, 0.0},
      span = 3.0,
      area = 3,
    }
  },
  --]]
  --[[
  {
    class = 'forces.get_constant_w',
    params = {
      name = 'engine',
      point = V3{0.0,0.0,0},
      force = V3{4000.0,0.0,0},
    },
  }
  --]]

}

-- the wing: span 20 and area 32, so a chord of 1.6
model = {
  class = 'cube',
  params = {
    scale = { 1.6, 20.0, 0.15 },
    placement = V3{0.3, 0.0, 0.0}, -- the wing's centre of pressure
  }
}

shader = {
  class = 'uniform',
  parameters = {
    ambient = { 0.2, 0.2, 0.2 },
    diffuse = { 0.8, 0.8, 0.8 },
    specular = { 0.3, 0.3, 0.3 },
    shininess = 32.0,
  }
}

gravity = true
position = V3{0.0, 0.0, 0.0}
velocity = V3{0.0, 0.0, 0.0}

