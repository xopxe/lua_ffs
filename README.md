
# Lua Flight & Float Simulator

Pure Lua beginning of the implementation of a game-ish simulator. No good reason for it to exist.

First, it was developed as dual Lua / Luajit, later moved to only care for Lua5.3+.

It is to manage an ocean-covered planet where boats and submarines and balloons float,  planes fly, sailboats sail, and orcas attack yachts.

It implements...

* vector math
* rigid body physics simulator
* aero/hydro-dynamic foil and hull simulator
* ocean and atmospheric physics

A lot of code is ransacked all over the place, but the idea was to make it clean.

## Visualization dependencies

Note for self: At some point, I thought about displaying it using three.js from an integrated lumen http server. Whatever code it was lived in fvis-three/ and start_lumen.lua, now removed (git history has them).

Now all the visualization is OpenGL through MoonGL:

```sh
sudo apt install libglew-dev
git clone https://github.com/stetre/moongl
cd moongl
make 
sudo make install
cd ..
sudo apt install libglfw3 libglfw3-dev
git clone https://github.com/stetre/moonglfw
cd moonglfw
make 
sudo make install
cd ..
git clone https://github.com/stetre/moonimage
cd moonimage
make
sudo make install
cd ..
git clone https://github.com/stetre/moonglmath
cd moonglmath
make
sudo make install
```

Also, there is some code around to write data for gnuplot, especially for debugging purposes.

On Wayland, the visualizer uses GLFW's X11 platform because GLEW requires GLX; XWayland must be available.

## How to run

```sh
lua start.lua
```

In the start_lua file, you will find a reference to world/* files, which define scenarios. You can start from here to see what sort of stuff you can do. Also, there are simulation parameters.

## Tests

The physics (everything under fsim/, the loader and the world/ scenarios) has tests that run headless, with no dependencies. From the project root:

```sh
lua5.3 tests/run.lua                         # all tests
lua5.3 tests/run.lua tests/test_forces.lua   # one file
VERBOSE=1 lua5.3 tests/run.lua               # with tracebacks
```

Tests marked `xfail` document known bugs: they are expected to fail and don't break the run. If one starts passing, the run fails with `XPASS` so you can turn it into a regular `T.test`.

## Who

<jvisca@fing.edu.uy> - [Grupo MINA](https://www.fing.edu.uy/inco/grupos/mina/), Facultad de Ingeniería - Udelar, 2024

## License

MIT
