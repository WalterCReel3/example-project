#pragma once

#include <cstddef>
#include <cstdint>
#include <string>

//============================================================================
//
// Controller mappings for devices SDL does not know
//
//     rig::apply_target_mappings();   // with the joystick subsystem up
//
// rig::Pad does this itself, every time it is built and before it opens
// anything, so a demo never calls it. SDL frees the mappings it holds when the
// last joystick subsystem user quits, so a Pad built after that needs them
// again; a device that already has a mapping is skipped, which makes a repeat
// harmless.
//
// WHY. A Pad prefers SDL's GameController path, where buttons arrive already
// named. SDL puts a device on it from, in this order of precedence:
//
//   1. SDL_GAMECONTROLLERCONFIG, the field override (USER priority);
//   2. SDL_GAMECONTROLLERCONFIG_FILE and SDL's own database (API and DEFAULT
//      priority, loaded when the joystick subsystem comes up);
//   3. on Linux, a mapping SDL builds itself for an evdev device that reports
//      BTN_SOUTH, the Linux gamepad specification:
//      LINUX_JoystickGetGamepadMapping in SDL 2.32.10 reads the device's own
//      key codes. A handheld whose input driver follows the specification needs
//      no entry anywhere. One that does not report BTN_SOUTH gets no automatic
//      mapping.
//
// This is the route for what is left: a mapping string that ships with one
// target's build, or one collected on a device and dropped into the bundle as
// gamecontrollerdb.txt.
//
// It is offered only for a joystick that is attached, that SDL has no mapping
// for once 1-3 have run, and whose GUID the string names. So it can never
// replace anything SDL already decided, and SDL_GAMECONTROLLERCONFIG and
// SDL_GAMECONTROLLERCONFIG_FILE stay what they were meant to be: a way to fix
// a pad in the field without a rebuild. Added with
// SDL_GameControllerAddMapping, which SDL stores at API priority. SDL's own
// choice among the mappings it holds for a device is not by priority alone: a
// mapping that carries the device's CRC beats one that carries none whatever
// their priorities, so a USER line with no CRC does not displace an API or
// DEFAULT line that has one. Priority decides only which of two lines with the
// same GUID and CRC is kept. What rig does is described below.
//
// A target whose table is empty, which is every target today, adds nothing and
// changes nothing. Tables are per target: cmake builds rig/mappings/
// <WREEL_TARGET_ID>.cc when that exists and rig/mappings/none.cc otherwise, so
// the choice is made when the library is built and costs no branch.
//
// Matching is SDL's own (SDL_PrivateMatchControllerMappingForGUID and
// SDL_PrivateGetControllerMappingForGUID in SDL 2.32.10):
//
//   - a string whose GUID carries a name CRC, or that has a crc: field, matches
//     only a device whose name has that CRC. SDL stores it that way, with the
//     CRC cleared from the GUID. A string with no CRC matches any name, which
//     is how a database writes them.
//   - the version is compared first; when nothing matches, it is ignored if the
//     device names a vendor and a product.
//
// So is the choice among several strings that match one device. The strings of
// a source are first reduced to what SDL would hold after adding them in order
// (SDL_PrivateAddMappingForGUID): of two strings with the same GUID and CRC the
// later replaces the earlier, except that a string with a CRC written after one
// with the same GUID and no CRC is held beside it and the earlier of the CRC
// pair is found first. Of what is held, strings with the device's CRC are
// offered before strings with none, each in the order SDL holds them, and exact
// versions before ignored ones. Where two lines collapse, or one is never
// reached, the log says which.
//
// The GUID rig::Pad and wreel-probe print carries the CRC, so a line copied out
// of a log only fits the firmware it was collected on. Strip bytes 2-3 (the
// four digits after the first four) to write one for every firmware; a stripped
// line is a string with no CRC, so a line with a CRC for the same device, in
// SDL's database or in SDL_GAMECONTROLLERCONFIG_FILE, beats it. A line whose
// platform: field names another platform is skipped, as SDL's own file loader
// skips it.
//
// Candidates are offered one after another until SDL reports the device as a
// game controller. Each one tried is logged.
//
// WHAT AN ENTRY MUST CARRY. The mapping in SDL's own format, where it came
// from, and whether that source is enough to call it confirmed. An entry is
// confirmed only when a cited, licence-compatible source supports it. One a
// person wrote from a guess, or from a device nobody here has held, is
// confirmed = false and is logged as unconfirmed every time it is used.
//
//============================================================================
namespace rig
{

struct MappingEntry {
    // "<guid>,<name>,a:b0,b:b1,...,platform:Linux," — the format documented in
    // SDL_gamecontroller.h. The GUID is the one rig::Pad logs for the device.
    const char* mapping;

    // Where the string came from: a database and its licence, or "collected on
    // <device> <date>". Never empty; test_rig_mappings enforces it.
    const char* source;

    bool confirmed;
};

struct MappingTable {
    const MappingEntry* entries; // null when count is 0
    std::size_t count;
};

// The table compiled in for this target. Defined once per target in
// rig/mappings/.
MappingTable target_mappings();

// What SDL reads out of a joystick GUID (SDL_GetJoystickGUIDInfo), decoded here
// so that rig needs no SDL newer than 2.0.x: that function is SDL 2.26. A GUID
// has the standard form when its 16-bit little-endian bus (bytes 0-1) is below
// 0x20 or is 0xFF and the words at bytes 6 and 10 are zero: then the CRC of the
// name, vendor, product and version are the words at bytes 2, 4, 8 and 12. A
// GUID with such a bus and nonzero words there carries only the CRC; any other
// GUID carries nothing.
struct GuidInfo {
    std::uint16_t vendor;
    std::uint16_t product;
    std::uint16_t version;
    std::uint16_t crc;
};

GuidInfo decode_guid(const std::uint8_t (&data)[16]);

// Text of <asset root>/gamecontrollerdb.txt, one mapping per line, or empty
// when there is no such file. Optional, so a bundle with no data/ directory
// is not warned about. Lines that are blank or start with '#' are ignored when
// it is applied, as are a leading UTF-8 byte order mark and indentation.
// Entries need not carry a platform field.
std::string read_bundle_mappings();

// Offers each entry of `table`, and each line of `bundle`, to every attached
// joystick that has no SDL mapping and whose GUID it names, until the device
// is a game controller; the bundle is tried first because it is the one a
// person put there on purpose. Logs, at
// info level, one line per joystick saying which route gave it its mapping —
// or that none did. Returns how many joysticks this call mapped.
int apply_mappings(const MappingTable& table, const std::string& bundle);

// apply_mappings(target_mappings(), read_bundle_mappings()).
int apply_target_mappings();

} // namespace rig
