local T = require 'tests.lib'
local aabb = require 'fsim.aabb'
local vec3 = require 'fsim.vec3'

T.test('new from two points, center and scale', function()
  local bb = aabb.new(vec3.new{1, -2, 0}, vec3.new{-1, 2, 4})
  T.vnear(bb.min, {-1, -2, 0})
  T.vnear(bb.max, {1, 2, 4})
  T.vnear(bb.center, {0, 0, 2})
  T.vnear(bb.scale, {2, 4, 4})
end)

T.test('add_point and merge grow the box', function()
  local bb = aabb.new(vec3.new{0, 0, 0})
  bb:add_point(vec3.new{1, 1, 1})
  T.vnear(bb.center, {0.5, 0.5, 0.5})
  bb:merge(aabb.new(vec3.new{-1, 0, 0}, vec3.new{0, 3, 0}))
  T.vnear(bb.min, {-1, 0, 0})
  T.vnear(bb.max, {1, 3, 1})
  T.vnear(bb.scale, {2, 3, 1})
end)

T.test('tostring and concatenation', function()
  local bb = aabb.new(vec3.new{0, 0, 0}, vec3.new{1, 2, 3})
  local s = tostring(bb)
  T.eq(s, 'AABB (0,0,0) (1,2,3)')
  T.eq(bb .. '!', s .. '!')
  T.eq('box: ' .. bb, 'box: ' .. s)
  T.eq(bb .. bb, s .. s)
  T.eq(1 .. bb, '1' .. s)
end)
