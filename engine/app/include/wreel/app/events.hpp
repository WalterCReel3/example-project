#pragma once

#include <SDL.h>

#include <wreel/rig/input.hpp>

namespace app
{

// The top of every demo frame: starts the Pad's frame, then feeds it every
// pending SDL event. on_event sees each event after the Pad has, for the keys a
// demo reads directly (metaballs' 1-8, say); quit and button state are read off
// the Pad afterwards.
template<class OnEvent>
void pump_events(rig::Pad& pad, OnEvent&& on_event)
{
    pad.begin_frame();

    SDL_Event event;
    while (SDL_PollEvent(&event) != 0) {
        pad.handle_event(event);
        on_event(event);
    }
}

inline void pump_events(rig::Pad& pad)
{
    pump_events(pad, [](const SDL_Event&) {});
}

} // namespace app
