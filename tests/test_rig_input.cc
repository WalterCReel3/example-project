// rig::Pad — edges, and the analogue axes, under synthetic SDL events.
//
// Events are fed straight to handle_event(); nothing is pushed through SDL's
// queue, so there is no pump to race and the order is the test's own. They
// carry which = -1, which is the instance id a Pad holds while it has no
// device. A real SDL instance id is never negative, so these cannot be mistaken
// for a live pad's events — but a Pad that *did* find a device holds that
// device's id instead, and then the events are rightly ignored. Every case
// guards on that with attached() and skips, rather than fail on a machine with
// a pad plugged in.
//
// What this cannot show: that a real stick or a real dpad-on-axis pad raises
// these events with these values. That needs the device.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include <SDL.h>

#include <wreel/rig/input.hpp>

namespace
{

constexpr int no_device = -1;

bool attached(const rig::Pad& pad)
{
    return pad.description() != "keyboard only";
}

SDL_Event key(Uint32 type, SDL_Keycode sym)
{
    SDL_Event event;
    SDL_zero(event);
    event.type = type;
    event.key.keysym.sym = sym;
    return event;
}

SDL_Event controller_axis(SDL_GameControllerAxis axis, int value)
{
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_CONTROLLERAXISMOTION;
    event.caxis.which = no_device;
    event.caxis.axis = static_cast<Uint8>(axis);
    event.caxis.value = static_cast<Sint16>(value);
    return event;
}

SDL_Event joy_axis(int axis, int value)
{
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_JOYAXISMOTION;
    event.jaxis.which = no_device;
    event.jaxis.axis = static_cast<Uint8>(axis);
    event.jaxis.value = static_cast<Sint16>(value);
    return event;
}

SDL_Event hat(int value)
{
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_JOYHATMOTION;
    event.jhat.which = no_device;
    event.jhat.hat = 0;
    event.jhat.value = static_cast<Uint8>(value);
    return event;
}

} // namespace

TEST_CASE("released() is the mirror of pressed()")
{
    rig::Pad pad;
    pad.handle_event(key(SDL_KEYDOWN, SDLK_SPACE));
    CHECK(pad.pressed(rig::Button::A));
    CHECK_FALSE(pad.released(rig::Button::A));

    pad.begin_frame();
    CHECK(pad.down(rig::Button::A));
    CHECK_FALSE(pad.pressed(rig::Button::A));

    pad.handle_event(key(SDL_KEYUP, SDLK_SPACE));
    CHECK_FALSE(pad.down(rig::Button::A));
    CHECK(pad.released(rig::Button::A));
    CHECK_FALSE(pad.pressed(rig::Button::A));

    pad.begin_frame();
    CHECK_FALSE(pad.released(rig::Button::A));
}

TEST_CASE("released() fires on a real release only, and an out-of-range "
          "button is false")
{
    rig::Pad pad;
    // Up with nothing down: no edge.
    pad.handle_event(key(SDL_KEYUP, SDLK_SPACE));
    CHECK_FALSE(pad.released(rig::Button::A));
    CHECK_FALSE(pad.released(rig::Button::Count));

    // Press and release inside one frame: both edges are reported.
    pad.handle_event(key(SDL_KEYDOWN, SDLK_SPACE));
    pad.handle_event(key(SDL_KEYUP, SDLK_SPACE));
    CHECK(pad.pressed(rig::Button::A));
    CHECK(pad.released(rig::Button::A));
}

TEST_CASE("a stick pushed past the dead zone holds a direction")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 32767));
    CHECK(pad.down(rig::Button::Right));
    CHECK(pad.pressed(rig::Button::Right));
    CHECK_FALSE(pad.down(rig::Button::Left));

    pad.begin_frame();
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, -32768));
    CHECK_FALSE(pad.down(rig::Button::Right));
    CHECK(pad.released(rig::Button::Right));
    CHECK(pad.down(rig::Button::Left));
    CHECK(pad.pressed(rig::Button::Left));

    pad.begin_frame();
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTY, -32768));
    CHECK(pad.down(rig::Button::Up));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTY, 32767));
    CHECK_FALSE(pad.down(rig::Button::Up));
    CHECK(pad.down(rig::Button::Down));
}

TEST_CASE("the dead zone: the threshold itself is not a direction")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(
        controller_axis(SDL_CONTROLLER_AXIS_LEFTX, rig::axis_dead_zone));
    CHECK_FALSE(pad.down(rig::Button::Right));
    pad.handle_event(
        controller_axis(SDL_CONTROLLER_AXIS_LEFTX, -rig::axis_dead_zone));
    CHECK_FALSE(pad.down(rig::Button::Left));

    pad.handle_event(
        controller_axis(SDL_CONTROLLER_AXIS_LEFTX, rig::axis_dead_zone + 1));
    CHECK(pad.down(rig::Button::Right));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 0));
    CHECK_FALSE(pad.down(rig::Button::Right));
    CHECK(pad.released(rig::Button::Right));
}

TEST_CASE("a held stick reports pressed() once however many events arrive")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 20000));
    pad.begin_frame();
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 25000));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 32767));
    CHECK(pad.down(rig::Button::Right));
    CHECK_FALSE(pad.pressed(rig::Button::Right));
}

TEST_CASE("stick jitter inside the dead zone does not release a held dpad "
          "direction")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(hat(SDL_HAT_LEFT));
    pad.begin_frame();
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 100));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 0));
    CHECK(pad.down(rig::Button::Left));
    CHECK_FALSE(pad.released(rig::Button::Left));
}

TEST_CASE("the right stick and the triggers reach no button")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_RIGHTX, 32767));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_RIGHTY, 32767));
    pad.handle_event(controller_axis(SDL_CONTROLLER_AXIS_TRIGGERLEFT, 32767));
    for (int i = 0; i < static_cast<int>(rig::Button::Count); ++i) {
        CHECK_FALSE(pad.down(static_cast<rig::Button>(i)));
    }
}

TEST_CASE("a raw joystick's axes 0 and 1 are a dpad reported on axes")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    pad.handle_event(joy_axis(0, -32767));
    CHECK(pad.down(rig::Button::Left));
    pad.handle_event(joy_axis(0, 0));
    CHECK_FALSE(pad.down(rig::Button::Left));
    CHECK(pad.released(rig::Button::Left));

    pad.handle_event(joy_axis(1, 32767));
    CHECK(pad.down(rig::Button::Down));
    pad.handle_event(joy_axis(1, 0));
    CHECK_FALSE(pad.down(rig::Button::Down));

    // Axis 2 onward is not a direction.
    pad.handle_event(joy_axis(2, 32767));
    pad.handle_event(joy_axis(5, -32767));
    for (int i = 0; i < static_cast<int>(rig::Button::Count); ++i) {
        CHECK_FALSE(pad.down(static_cast<rig::Button>(i)));
    }
}

TEST_CASE("axis events for another device are ignored")
{
    rig::Pad pad;
    if (attached(pad)) {
        return;
    }

    SDL_Event event = controller_axis(SDL_CONTROLLER_AXIS_LEFTX, 32767);
    event.caxis.which = 7;
    pad.handle_event(event);
    event = joy_axis(0, 32767);
    event.jaxis.which = 7;
    pad.handle_event(event);
    CHECK_FALSE(pad.down(rig::Button::Right));
}
