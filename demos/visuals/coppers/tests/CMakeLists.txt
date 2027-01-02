# coppers' own tests. Registered from ../CMakeLists.txt inside
# `if(AGNUS_BUILD_TESTS)`; SOURCES are relative to this directory, so the demo's
# own files are ../name.cc.

# demos/visuals/coppers/bars.cc is compiled into the test rather than linked,
# because the demo is an executable and its sources are not a library. Worth a
# library if a second consumer ever appears; not worth one for a single test.
agnus_add_test(test_bars
               SOURCES test_bars.cc ../bars.cc
               LIBS agnus::gfx)

# Loads the real data/glyphs-16x16.png. Needs no video subsystem: IMG_Load does
# not require one, so the whole glyph path is covered headlessly and under qemu.
agnus_add_test(test_glyphs
               SOURCES test_glyphs.cc ../glyphs.cc
               LIBS agnus::loaders_image agnus::rig agnus::gfx)

# Opens the mixer under the dummy audio driver and loads the real .mod files, so
# it covers libxmp actually accepting and rejecting them rather than a stand-in.
# Without a dummy audio driver (miyoomini) the playback cases skip and a silence
# case runs in their place.
agnus_add_test(test_playlist
               SOURCES test_playlist.cc ../playlist.cc
               LIBS agnus::audio agnus::rig)
