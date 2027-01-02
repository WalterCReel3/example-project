// Whether this SDL was built with the dummy audio driver.
//
// cmake/Testing.cmake asks every test for SDL_AUDIODRIVER=dummy so that a
// device opens deterministically with no sound card. The miyoomini SDL2 is
// built with SDL_DUMMYAUDIO off (cmake/Dependencies.cmake: the only audio
// driver there is MI_AO), so on that target the request names a driver that
// does not exist, SDL_InitSubSystem(SDL_INIT_AUDIO) fails, and
// audio::Device::available() is false however the test is run. Suites that
// need an open device are skipped there, and the silent-degradation contract
// is asserted instead.
//
// The drivers SDL was compiled with are listed without initialising anything,
// so this is also safe at static-initialisation time, which is when
// doctest::skip() reads it.

#pragma once

#include <SDL_audio.h>

#include <cstring>

namespace test
{

inline bool dummy_audio_compiled()
{
    const int count = SDL_GetNumAudioDrivers();
    for (int i = 0; i < count; ++i) {
        if (std::strcmp(SDL_GetAudioDriver(i), "dummy") == 0) {
            return true;
        }
    }
    return false;
}

} // namespace test
