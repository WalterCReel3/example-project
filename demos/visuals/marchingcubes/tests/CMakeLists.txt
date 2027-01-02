# mc.cc and shaders.cc are compiled in for the reason test_bars gives: the demo
# is an executable and its sources are not a library. Most of this test is pure
# arithmetic on a grid; the cases that need a GLES2 context return without
# asserting when there is none, like test_metaballs.
wreel_add_test(test_marchingcubes
               SOURCES test_marchingcubes.cc ../mc.cc ../shaders.cc
               LIBS wreel::gfx)
