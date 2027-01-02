# shaders.cc is compiled in rather than linked, for the reason
# demos/visuals/coppers/tests/CMakeLists.txt gives for test_bars: the demo is an
# executable and its sources are not a library.
agnus_add_test(test_metaballs
               SOURCES test_metaballs.cc ../shaders.cc
               LIBS agnus::gfx)
