# orchard/player.cc, actors.cc and rules.cc are compiled in rather than linked:
# the demo is an executable and its sources are not a library. They are the half
# of orchard that has no gfx and no rig in it, which is what lets the real
# data/orchard.tmx be crossed here without a window — the map's 48 px branch
# steps and 32 px ground walls are a claim about playability that loading the
# file cannot check.
wreel_add_test(test_orchard
               SOURCES test_orchard.cc ../player.cc ../actors.cc ../rules.cc
               LIBS wreel::game wreel::gfx wreel::loaders wreel::rig
                    wreel::posix)
