// wreel-probe --input — press-to-identify.
//
// Opens every joystick SDL lists and prints, as they happen, the raw button,
// hat and axis events with their indices and values, plus the GameController
// names for the ones SDL has a mapping for. That is what writing an SDL mapping
// string for a pad needs: its GUID and name, how many of each control it has,
// and which index each physical control arrives as.
//
// Needs SDL's joystick and event subsystems and nothing else. Video is brought
// up if it will come up, so a firmware whose pad is really a keyboard (the
// Miyoo Mini) shows its key presses too, and its absence is not an error: this
// is for finding out what a device does, so it carries on with what it has.
//
// Ends on the timeout, on SDL_QUIT, or when any one control has been held for
// long_press — so the operator can stop it from the device without a keyboard.

#include "input.hpp"

#include <SDL.h>

#include <cstddef>
#include <cstdio>
#include <cstring>
#include <string>
#include <utility>
#include <vector>

#include <wreel/rig/mappings.hpp>
#include <wreel/util/logging.hpp>

namespace
{

// Held this long, one control ends the run.
constexpr Uint32 long_press = 3000;

// An axis is reported again only after it moves this far from the value last
// reported, out of SDL's +-32767. A stick at rest wanders by less, and the log
// would otherwise be nothing but that.
constexpr int axis_step = 4096;

struct Device {
    SDL_JoystickID id;
    int index;
    SDL_Joystick* stick;
    SDL_GameController* controller; // null when SDL has no mapping

    std::vector<bool> button_seen;
    std::vector<Uint8> hat_seen; // union of the directions each hat reported
    std::vector<Sint16> axis_last;
    std::vector<Sint16> axis_min;
    std::vector<Sint16> axis_max;
    std::vector<bool> axis_seen;

    // The controller axes are derived from the joystick ones, so they repeat
    // the same stream; the same step keeps them as quiet.
    Sint16 controller_axis_last[SDL_CONTROLLER_AXIS_MAX];
};

// What is held, for the long-press test.
struct Held {
    int kind; // 0 joystick button, 1 hat, 2 key
    SDL_JoystickID id;
    int number;
    Uint32 since;
};

double seconds_since(Uint32 start)
{
    return static_cast<double>(SDL_GetTicks() - start) / 1000.0;
}

std::string hat_name(Uint8 value)
{
    if (value == SDL_HAT_CENTERED) {
        return "centred";
    }
    std::string text;
    const struct {
        Uint8 bit;
        const char* name;
    } directions[] = {{SDL_HAT_UP, "up"},
                      {SDL_HAT_RIGHT, "right"},
                      {SDL_HAT_DOWN, "down"},
                      {SDL_HAT_LEFT, "left"}};
    for (const auto& direction : directions) {
        if (value & direction.bit) {
            text += text.empty() ? "" : "+";
            text += direction.name;
        }
    }
    return text;
}

// A comma in a name would end the name field of a mapping string.
std::string without_commas(const char* name)
{
    std::string text(name ? name : "unnamed");
    for (char& c : text) {
        if (c == ',') {
            c = ' ';
        }
    }
    return text;
}

void open_device(std::vector<Device>& devices, int index)
{
    SDL_Joystick* stick = SDL_JoystickOpen(index);
    if (!stick) {
        std::printf("[%d] could not open: %s\n", index, SDL_GetError());
        return;
    }

    Device device;
    std::memset(device.controller_axis_last, 0,
                sizeof(device.controller_axis_last));
    device.id = SDL_JoystickInstanceID(stick);
    device.index = index;
    device.stick = stick;
    device.controller =
        SDL_IsGameController(index) ? SDL_GameControllerOpen(index) : nullptr;
    device.button_seen.assign(SDL_JoystickNumButtons(stick), false);
    device.hat_seen.assign(SDL_JoystickNumHats(stick), 0);
    const int axes = SDL_JoystickNumAxes(stick);
    device.axis_last.assign(axes, 0);
    device.axis_min.assign(axes, 0);
    device.axis_max.assign(axes, 0);
    device.axis_seen.assign(axes, false);

    char guid[64] = {0};
    SDL_JoystickGetGUIDString(SDL_JoystickGetGUID(stick), guid, sizeof(guid));
    const char* const name = SDL_JoystickName(stick);

    std::printf("\n[%d] '%s'\n", index, name ? name : "(unnamed)");
    std::printf("    guid        %s\n", guid);
    std::printf("    usb ids     vendor 0x%04x  product 0x%04x  version "
                "0x%04x\n",
                SDL_JoystickGetVendor(stick), SDL_JoystickGetProduct(stick),
                SDL_JoystickGetProductVersion(stick));
    std::printf("    controls    %d axes, %d buttons, %d hats, %d balls\n",
                axes, SDL_JoystickNumButtons(stick), SDL_JoystickNumHats(stick),
                SDL_JoystickNumBalls(stick));

    if (device.controller) {
        char* mapping = SDL_GameControllerMapping(device.controller);
        std::printf("    controller  yes, SDL has a mapping:\n");
        std::printf("                %s\n", mapping ? mapping : "(none)");
        SDL_free(mapping);
    } else {
        std::printf(
            "    controller  NO - raw joystick; rig::Pad would guess\n");
    }

    // The two fields every mapping string starts with, ready to be extended
    // with `a:b0,b:b1,...` from the events below.
    std::printf("    stub        %s,%s,platform:Linux,\n", guid,
                without_commas(name).c_str());

    devices.push_back(std::move(device));
}

void close_device(Device& device)
{
    if (device.controller) {
        SDL_GameControllerClose(device.controller);
    }
    SDL_JoystickClose(device.stick);
}

Device* find(std::vector<Device>& devices, SDL_JoystickID id)
{
    for (Device& device : devices) {
        if (device.id == id) {
            return &device;
        }
    }
    return nullptr;
}

void release(std::vector<Held>& held, int kind, SDL_JoystickID id, int number)
{
    for (std::size_t i = 0; i < held.size(); ++i) {
        if (held[i].kind == kind && held[i].id == id &&
            held[i].number == number) {
            held.erase(held.begin() + static_cast<std::ptrdiff_t>(i));
            return;
        }
    }
}

void press(std::vector<Held>& held, int kind, SDL_JoystickID id, int number)
{
    release(held, kind, id, number);
    held.push_back({kind, id, number, SDL_GetTicks()});
}

void summarise(const std::vector<Device>& devices)
{
    std::printf("\n== Seen ==\n");
    if (devices.empty()) {
        std::printf("  no joystick was attached\n");
    }
    for (const Device& device : devices) {
        std::printf("[%d]\n", device.index);

        std::string buttons;
        for (std::size_t b = 0; b < device.button_seen.size(); ++b) {
            if (device.button_seen[b]) {
                buttons += (buttons.empty() ? "b" : " b") + std::to_string(b);
            }
        }
        std::printf("    buttons pressed  %s\n",
                    buttons.empty() ? "(none)" : buttons.c_str());

        for (std::size_t h = 0; h < device.hat_seen.size(); ++h) {
            std::printf("    hat %zu            %s\n", h,
                        device.hat_seen[h]
                            ? hat_name(device.hat_seen[h]).c_str()
                            : "(none)");
        }
        for (std::size_t a = 0; a < device.axis_seen.size(); ++a) {
            if (device.axis_seen[a]) {
                std::printf("    axis %zu           %d .. %d\n", a,
                            device.axis_min[a], device.axis_max[a]);
            } else {
                std::printf("    axis %zu           (did not move)\n", a);
            }
        }
    }
}

} // namespace

int run_input_mode(int seconds)
{
    std::setvbuf(stdout, nullptr, _IOLBF, 0);

    // Without a window to hold focus, joystick events are dropped on some
    // drivers.
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");

    // The route lines rig logs for each pad are the point of running this.
    util::log_set_level(util::LogInfo);

    if (SDL_Init(SDL_INIT_JOYSTICK | SDL_INIT_GAMECONTROLLER |
                 SDL_INIT_EVENTS) != 0) {
        std::fprintf(stderr, "SDL_Init(joystick) failed: %s\n", SDL_GetError());
        return 1;
    }

    SDL_Window* window = nullptr;
    if (SDL_InitSubSystem(SDL_INIT_VIDEO) == 0) {
        window =
            SDL_CreateWindow("wreel-probe", SDL_WINDOWPOS_UNDEFINED,
                             SDL_WINDOWPOS_UNDEFINED, 64, 64, SDL_WINDOW_SHOWN);
        std::printf("video: %s, window %s\n",
                    SDL_GetCurrentVideoDriver() ? SDL_GetCurrentVideoDriver()
                                                : "(none)",
                    window ? "open, keyboard events will show"
                           : "not created, keyboard events may not show");
    } else {
        std::printf("video: unavailable (%s); joystick events only\n",
                    SDL_GetError());
    }

    // The same step a demo's rig::Pad takes, so what this prints is what a demo
    // would get: a mapping from the build's table or the bundle's
    // gamecontrollerdb.txt shows up as "controller yes".
    const int mapped = rig::apply_target_mappings();
    std::printf("rig mappings applied: %d joystick(s)\n", mapped);

    std::printf("\n%d joystick(s). Press every control, one at a time. Stops "
                "after %d s, or when one control is held for %u s.\n",
                SDL_NumJoysticks(), seconds, long_press / 1000);

    std::vector<Device> devices;
    for (int i = 0; i < SDL_NumJoysticks(); ++i) {
        open_device(devices, i);
    }
    std::printf("\n== Events ==\n");

    std::vector<Held> held;
    const Uint32 start = SDL_GetTicks();
    const char* reason = "timeout";

    for (bool running = true; running;) {
        if (SDL_GetTicks() - start >= static_cast<Uint32>(seconds) * 1000U) {
            break;
        }
        for (const Held& h : held) {
            if (SDL_GetTicks() - h.since >= long_press) {
                std::printf("[%7.3fs] held for %u s, stopping\n",
                            seconds_since(start), long_press / 1000);
                reason = "long press";
                running = false;
            }
        }

        SDL_Event event;
        if (!SDL_WaitEventTimeout(&event, 50)) {
            continue;
        }
        const double t = seconds_since(start);

        switch (event.type) {
        case SDL_QUIT:
            reason = "SDL_QUIT";
            running = false;
            break;

        case SDL_JOYDEVICEADDED:
            // SDL queues one of these for each joystick already attached when
            // it starts, and those are open by now.
            if (!find(devices,
                      SDL_JoystickGetDeviceInstanceID(event.jdevice.which))) {
                std::printf("[%7.3fs] joystick %d added\n", t,
                            event.jdevice.which);
                rig::apply_target_mappings();
                open_device(devices, event.jdevice.which);
            }
            break;

        case SDL_JOYDEVICEREMOVED:
            std::printf("[%7.3fs] joystick instance %d removed\n", t,
                        event.jdevice.which);
            if (Device* device = find(devices, event.jdevice.which)) {
                close_device(*device);
                device->stick = nullptr;
                device->controller = nullptr;
                device->id = -1;
            }
            break;

        case SDL_JOYBUTTONDOWN:
        case SDL_JOYBUTTONUP: {
            const bool down = event.type == SDL_JOYBUTTONDOWN;
            Device* device = find(devices, event.jbutton.which);
            const int index = device ? device->index : -1;
            std::printf("[%7.3fs] dev %d  button %d  %s\n", t, index,
                        event.jbutton.button, down ? "DOWN" : "up");
            if (device && event.jbutton.button < device->button_seen.size()) {
                device->button_seen[event.jbutton.button] = true;
            }
            if (down) {
                press(held, 0, event.jbutton.which, event.jbutton.button);
            } else {
                release(held, 0, event.jbutton.which, event.jbutton.button);
            }
            break;
        }

        case SDL_JOYHATMOTION: {
            Device* device = find(devices, event.jhat.which);
            const int index = device ? device->index : -1;
            std::printf("[%7.3fs] dev %d  hat %d  value %u (%s)\n", t, index,
                        event.jhat.hat, static_cast<unsigned>(event.jhat.value),
                        hat_name(event.jhat.value).c_str());
            if (device && event.jhat.hat < device->hat_seen.size()) {
                device->hat_seen[event.jhat.hat] |= event.jhat.value;
            }
            if (event.jhat.value != SDL_HAT_CENTERED) {
                press(held, 1, event.jhat.which, event.jhat.hat);
            } else {
                release(held, 1, event.jhat.which, event.jhat.hat);
            }
            break;
        }

        case SDL_JOYAXISMOTION: {
            Device* device = find(devices, event.jaxis.which);
            if (!device || event.jaxis.axis >= device->axis_seen.size()) {
                break;
            }
            const std::size_t axis = event.jaxis.axis;
            const int value = event.jaxis.value;
            if (value < device->axis_min[axis]) {
                device->axis_min[axis] = event.jaxis.value;
            }
            if (value > device->axis_max[axis]) {
                device->axis_max[axis] = event.jaxis.value;
            }
            const int moved = value - device->axis_last[axis];
            if (moved >= axis_step || moved <= -axis_step) {
                device->axis_last[axis] = event.jaxis.value;
                device->axis_seen[axis] = true;
                std::printf("[%7.3fs] dev %d  axis %zu  value %d\n", t,
                            device->index, axis, value);
            }
            break;
        }

        case SDL_CONTROLLERBUTTONDOWN:
        case SDL_CONTROLLERBUTTONUP: {
            Device* device = find(devices, event.cbutton.which);
            const char* name = SDL_GameControllerGetStringForButton(
                static_cast<SDL_GameControllerButton>(event.cbutton.button));
            std::printf("[%7.3fs] dev %d    controller button %-14s %s\n", t,
                        device ? device->index : -1, name ? name : "?",
                        event.type == SDL_CONTROLLERBUTTONDOWN ? "DOWN" : "up");
            break;
        }

        case SDL_CONTROLLERAXISMOTION: {
            Device* device = find(devices, event.caxis.which);
            const char* name = SDL_GameControllerGetStringForAxis(
                static_cast<SDL_GameControllerAxis>(event.caxis.axis));
            if (device && event.caxis.axis < SDL_CONTROLLER_AXIS_MAX) {
                const int moved =
                    event.caxis.value -
                    device->controller_axis_last[event.caxis.axis];
                if (moved > -axis_step && moved < axis_step) {
                    break;
                }
                device->controller_axis_last[event.caxis.axis] =
                    event.caxis.value;
            }
            std::printf("[%7.3fs] dev %d    controller axis   %-14s %d\n", t,
                        device ? device->index : -1, name ? name : "?",
                        event.caxis.value);
            break;
        }

        case SDL_KEYDOWN:
        case SDL_KEYUP: {
            if (event.key.repeat) {
                break;
            }
            const bool down = event.type == SDL_KEYDOWN;
            std::printf("[%7.3fs] key  scancode %d  sym 0x%x  '%s'  %s\n", t,
                        static_cast<int>(event.key.keysym.scancode),
                        static_cast<unsigned>(event.key.keysym.sym),
                        SDL_GetKeyName(event.key.keysym.sym),
                        down ? "DOWN" : "up");
            if (down) {
                press(held, 2, 0, static_cast<int>(event.key.keysym.scancode));
            } else {
                release(held, 2, 0,
                        static_cast<int>(event.key.keysym.scancode));
            }
            break;
        }

        default:
            break;
        }
    }

    std::printf("\nstopped: %s, after %.1f s\n", reason, seconds_since(start));
    summarise(devices);

    for (Device& device : devices) {
        if (device.stick) {
            close_device(device);
        }
    }
    if (window) {
        SDL_DestroyWindow(window);
    }
    SDL_Quit();
    return 0;
}
