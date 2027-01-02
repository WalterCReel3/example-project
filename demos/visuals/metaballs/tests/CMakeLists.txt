# shaders.cc is compiled in rather than linked, for the reason test_bars gives:
# the demo is an executable and its sources are not a library.
wreel_add_test(test_metaballs
               SOURCES test_metaballs.cc ../shaders.cc
               LIBS wreel::gfx)
