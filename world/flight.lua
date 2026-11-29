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


-------------------------------------------------------------------
-- wing.data: x, z, vx, vz, and the wing's angle of attack (rad)
init, write, close = DATA_FILE('wing', function()
  local a = bodies.avion
  --local eu = a.orientation:to_euler()
  --print(WORLD.now, L.math.deg(eu[1]),L.math.deg(eu[2]),L.math.deg(eu[3]))
  return a.position[1], a.position[3], a.velocity[1], a.velocity[3], a.forces.wing.aoa
end)
