# mc.cc and shaders.cc are compiled in for the reason
# demos/visuals/coppers/tests/CMakeLists.txt gives for test_bars: the demo is an
# executable and its sources are not a library. Most of this test is pure
# arithmetic on a grid; the cases that need a GLES2 context return without
# asserting when there is none, like test_metaballs.
agnus_add_test(test_marchingcubes
               SOURCES test_marchingcubes.cc ../mc.cc ../shaders.cc
               LIBS agnus::gfx)
