#include <wreel/rig/mappings.hpp>

// Allwinner H700: RG35XX Plus/H/SP/2024, RG40XX, RG28XX.
//
// EMPTY, and deliberately so. No joystick GUID and no mapping string for any
// H700 device was found in SDL_GameControllerDB (zlib) or in any other public
// source with a licence this tree can take, and nobody here has held one: a
// string written now would be a guess presented as data.
//
// It may also stay empty. SDL builds a mapping by itself for an evdev device
// that reports BTN_SOUTH, so a firmware whose input driver follows the Linux
// gamepad specification needs no entry; see
// engine/rig/include/wreel/rig/mappings.hpp. What the device decides is whether
// `wreel-probe --input` prints "controller  yes" for the pad with no help from
// here.
//
// To add an entry: run `wreel-probe --input` on the device, write the string
// from its output, confirm every button lands, and record the firmware and
// date in `source` with confirmed = true. Without that, confirmed = false.

namespace rig
{

MappingTable target_mappings()
{
    return {nullptr, 0};
}

} // namespace rig
