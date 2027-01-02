// rig mappings — which joystick gets a mapping string, and from where.
//
// SDL's virtual joystick stands in for a device. It is a real entry in SDL's
// joystick list, with a GUID, and SDL derives no mapping for it (it is not of
// type SDL_JOYSTICK_TYPE_GAMECONTROLLER), so it behaves like a handheld pad
// that SDL does not know. Everything below runs SDL's own mapping code; nothing
// is mocked.
//
// SDL keeps its mapping table for as long as the joystick subsystem is up, so
// each case gives its device its own product id, which makes its own GUID, and
// a mapping added by one case cannot be found by another.
//
// What this cannot show: that SDL builds an automatic mapping for a real evdev
// pad, or what any real H700 device reports. That needs the device.

#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include <doctest/doctest.h>

#include <SDL.h>

#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include <wreel/rig/input.hpp>
#include <wreel/rig/mappings.hpp>
#include <wreel/util/logging.hpp>

namespace
{

// The hint is there because a joystick event is dropped unless a window has
// focus or this is on, and there is no window here.
struct Subsystem {
    Subsystem()
    {
        SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
        ok = SDL_InitSubSystem(SDL_INIT_GAMECONTROLLER) == 0;
    }
    ~Subsystem() { SDL_QuitSubSystem(SDL_INIT_GAMECONTROLLER); }
    bool ok;
};

// An arcade-stick-shaped virtual device: eight buttons, nothing else.
class VirtualDevice
{
public:
    explicit VirtualDevice(Uint16 product)
        : _index(-1)
    {
        SDL_VirtualJoystickDesc desc;
        SDL_zero(desc);
        desc.version = SDL_VIRTUAL_JOYSTICK_DESC_VERSION;
        desc.type = SDL_JOYSTICK_TYPE_ARCADE_STICK;
        desc.nbuttons = 8;
        desc.vendor_id = 0x1234;
        desc.product_id = product;
        desc.name = "Test Handheld";
        _index = SDL_JoystickAttachVirtualEx(&desc);
    }

    ~VirtualDevice()
    {
        if (_index >= 0) {
            SDL_JoystickDetachVirtual(_index);
        }
    }

    VirtualDevice(const VirtualDevice&) = delete;
    VirtualDevice& operator=(const VirtualDevice&) = delete;

    // Not every SDL has the virtual driver; the miyoomini one may not.
    bool ok() const { return _index >= 0; }
    int index() const { return _index; }

    // 32 hex digits, as rig::Pad logs it. With `crc` false the two bytes SDL
    // fills with a CRC of the name are zeroed, which is how a database writes
    // one.
    std::string guid(bool crc = true) const
    {
        char text[64] = {0};
        SDL_JoystickGetGUIDString(SDL_JoystickGetDeviceGUID(_index), text,
                                  sizeof(text));
        std::string result(text);
        if (!crc) {
            result.replace(4, 4, "0000");
        }
        return result;
    }

    // The GUID with bytes 2-3, the name CRC, replaced by `crc`: what a line
    // collected from a device with another name looks like.
    std::string guid_with_crc(Uint16 crc) const
    {
        char digits[5];
        std::snprintf(digits, sizeof(digits), "%02x%02x", crc & 0xff, crc >> 8);
        std::string result = guid();
        REQUIRE(result.compare(4, 4, digits) != 0);
        result.replace(4, 4, digits);
        return result;
    }

    // The GUID with the version bytes (12-13) replaced: the same device after
    // a firmware update bumped it.
    std::string guid_with_version(Uint16 version) const
    {
        char digits[5];
        std::snprintf(digits, sizeof(digits), "%02x%02x", version & 0xff,
                      version >> 8);
        std::string result = guid();
        REQUIRE(result.compare(24, 4, digits) != 0);
        result.replace(24, 4, digits);
        return result;
    }

private:
    int _index;
};

std::string mapping(const std::string& guid, const char* name)
{
    return guid + "," + name +
           ",a:b0,b:b1,start:b2,dpup:b3,dpdown:b4,dpleft:b5,dpright:b6,"
           "platform:Linux,";
}

// A one-entry table, owning nothing: the strings it points at outlive it.
struct Table {
    Table(const std::string& text, bool confirmed)
        : entry{text.c_str(), "test", confirmed}
    {
    }
    rig::MappingTable table() const { return {&entry, 1}; }
    rig::MappingEntry entry;
};

const rig::MappingTable no_table = {nullptr, 0};

std::string mapping_name(int index)
{
    char* text = SDL_GameControllerMappingForDeviceIndex(index);
    std::string result(text ? text : "");
    SDL_free(text);
    const std::size_t first = result.find(',');
    const std::size_t second = result.find(',', first + 1);
    return first == std::string::npos
               ? ""
               : result.substr(first + 1, second - first - 1);
}

// Whether SDL holds any mapping with this name, for any device: tells a line
// that was never offered from one that was offered and then did no good.
bool sdl_holds(const char* name)
{
    for (int i = 0; i < SDL_GameControllerNumMappings(); ++i) {
        char* text = SDL_GameControllerMappingForIndex(i);
        const bool found =
            text && std::strstr(text, (std::string(",") + name + ",").c_str());
        SDL_free(text);
        if (found) {
            return true;
        }
    }
    return false;
}

// What util::log_info writes while this exists, read back as one string.
class LogCapture
{
public:
    LogCapture()
        : _level(util::log_level())
    {
        const char* const dir = std::getenv("TMPDIR");
        _path =
            std::string(dir && *dir ? dir : "/tmp") + "/test_rig_mappings.log";
        util::log_set_level(util::LogInfo);
        REQUIRE(util::log_open_file(_path.c_str()));
    }

    ~LogCapture()
    {
        util::log_close_file();
        util::log_set_level(_level);
        std::remove(_path.c_str());
    }

    LogCapture(const LogCapture&) = delete;
    LogCapture& operator=(const LogCapture&) = delete;

    std::string text() const
    {
        std::string result;
        if (std::FILE* const file = std::fopen(_path.c_str(), "r")) {
            char buffer[512];
            std::size_t got;
            while ((got = std::fread(buffer, 1, sizeof(buffer), file)) > 0) {
                result.append(buffer, got);
            }
            std::fclose(file);
        }
        return result;
    }

    // Whether the pad was reported as mapped from exactly this route.
    bool names_route(const char* route) const
    {
        return text().find(std::string("mapping from ") + route + "\n") !=
               std::string::npos;
    }

private:
    util::LogLevel _level;
    std::string _path;
};

// One line of a scenario: with or without the CRC in its GUID, and what its
// name says it is.
struct Line {
    bool crc;
    const char* label;
};

std::string text_of(const std::vector<Line>& lines, const VirtualDevice& device)
{
    std::string text;
    for (const Line& line : lines) {
        text += mapping(device.guid(line.crc), line.label) + "\n";
    }
    return text;
}

// The name of the mapping SDL uses for a device once it has been given `lines`
// itself, one SDL_GameControllerAddMapping after another, and the name of the
// one rig chooses for another device with the same name, so the same CRC, given
// the same lines as text. Returns both.
struct Choice {
    std::string sdl;
    std::string rig;
};

Choice choose(const std::vector<Line>& lines, Uint16 product)
{
    Choice choice;
    const VirtualDevice by_sdl(product);
    const VirtualDevice by_rig(static_cast<Uint16>(product + 1));
    if (!by_sdl.ok() || !by_rig.ok()) {
        return choice;
    }
    for (const Line& line : lines) {
        REQUIRE(SDL_GameControllerAddMapping(
                    mapping(by_sdl.guid(line.crc), line.label).c_str()) >= 0);
    }
    choice.sdl = mapping_name(by_sdl.index());
    rig::apply_mappings(no_table, text_of(lines, by_rig));
    choice.rig = mapping_name(by_rig.index());
    return choice;
}

} // namespace

TEST_CASE("the table compiled into this target is well formed")
{
    // Whatever this target ships — nothing, today, everywhere — each entry
    // names a device, and says where it came from.
    const rig::MappingTable table = rig::target_mappings();
    CHECK((table.count == 0) == (table.entries == nullptr));
    for (std::size_t i = 0; i < table.count; ++i) {
        const rig::MappingEntry& entry = table.entries[i];
        REQUIRE(entry.mapping != nullptr);
        REQUIRE(entry.source != nullptr);
        CHECK(std::strlen(entry.source) > 0);
        CHECK(std::strlen(entry.mapping) > 33);
        CHECK(entry.mapping[32] == ',');
        for (int c = 0; c < 32; ++c) {
            CHECK(std::isxdigit(static_cast<unsigned char>(entry.mapping[c])));
        }
    }
}

TEST_CASE("a device SDL does not know is not a game controller to begin with")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0001);
    if (!device.ok()) {
        return;
    }
    CHECK_FALSE(SDL_IsGameController(device.index()));
}

TEST_CASE("an empty table and no bundle change nothing")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0002);
    if (!device.ok()) {
        return;
    }
    CHECK(rig::apply_mappings(no_table, "") == 0);
    CHECK_FALSE(SDL_IsGameController(device.index()));
}

TEST_CASE("an entry naming the device maps it")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0003);
    if (!device.ok()) {
        return;
    }
    const std::string text = mapping(device.guid(), "From The Table");
    const Table table(text, false);

    CHECK(rig::apply_mappings(table.table(), "") == 1);
    CHECK(SDL_IsGameController(device.index()));
    CHECK(mapping_name(device.index()) == "From The Table");

    // Idempotent: the device is mapped now, so a second call has nothing to do.
    CHECK(rig::apply_mappings(table.table(), "") == 0);
}

TEST_CASE("an entry for another device maps nothing")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0004);
    if (!device.ok()) {
        return;
    }
    const VirtualDevice other(0x0005);
    REQUIRE(other.ok());
    const std::string text = mapping(other.guid(), "The Other One");
    const Table table(text, true);

    CHECK(rig::apply_mappings(table.table(), "") == 1);
    CHECK_FALSE(SDL_IsGameController(device.index()));
    CHECK(SDL_IsGameController(other.index()));
}

TEST_CASE("the CRC SDL puts in a GUID does not stop a database-style entry")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0006);
    if (!device.ok()) {
        return;
    }
    REQUIRE(device.guid(true) != device.guid(false));
    const std::string text = mapping(device.guid(false), "No CRC");
    const Table table(text, false);

    CHECK(rig::apply_mappings(table.table(), "") == 1);
    CHECK(SDL_IsGameController(device.index()));
}

TEST_CASE("a mapping SDL already has is left alone")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0007);
    if (!device.ok()) {
        return;
    }
    // What the SDL_GAMECONTROLLERCONFIG file, the database or the driver would
    // have supplied before rig looked.
    const std::string existing = mapping(device.guid(), "Already There");
    REQUIRE(SDL_GameControllerAddMapping(existing.c_str()) >= 0);

    const std::string text = mapping(device.guid(), "From The Table");
    const Table table(text, true);
    CHECK(rig::apply_mappings(table.table(), text) == 0);
    CHECK(mapping_name(device.index()) == "Already There");
}

TEST_CASE("the bundle's file is tried before the table")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0008);
    if (!device.ok()) {
        return;
    }
    const std::string from_table = mapping(device.guid(), "From The Table");
    const Table table(from_table, true);
    const std::string from_file = mapping(device.guid(), "From The File");

    CHECK(rig::apply_mappings(table.table(), from_file + "\n") == 1);
    CHECK(mapping_name(device.index()) == "From The File");
}

TEST_CASE("bundle text: comments, blanks, CRLF and junk are tolerated")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0009);
    if (!device.ok()) {
        return;
    }
    const std::string good = mapping(device.guid(), "Good Line");
    // The junk line names this device but is not a mapping SDL accepts, so it
    // is reported and the line after it still counts.
    const std::string junk = device.guid() + "\n";
    const std::string text = "# collected on the device\r\n"
                             "\r\n"
                             "not a mapping at all\r\n" +
                             junk + "   \n" + good + "\r\n";

    CHECK(rig::apply_mappings(no_table, text) == 1);
    CHECK(mapping_name(device.index()) == "Good Line");
}

TEST_CASE("a mapping string with a malformed GUID is never offered")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x000a);
    if (!device.ok()) {
        return;
    }
    // Right length, one character that is not hex.
    std::string guid = device.guid();
    guid[10] = 'z';
    const std::string text = mapping(guid, "Bad GUID");
    const Table table(text, false);

    CHECK(rig::apply_mappings(table.table(), text) == 0);
    CHECK_FALSE(SDL_IsGameController(device.index()));
}

TEST_CASE("a Pad takes the GameController path once the device is mapped")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x000b);
    if (!device.ok()) {
        return;
    }
    SDL_Joystick* const stick = SDL_JoystickOpen(device.index());
    REQUIRE(stick != nullptr);

    {
        rig::Pad raw;
        CHECK_FALSE(raw.mapped());
    }

    const std::string text = mapping(device.guid(), "Mapped Handheld");
    const Table table(text, false);
    REQUIRE(rig::apply_mappings(table.table(), "") == 1);

    rig::Pad pad;
    CHECK(pad.mapped());

    // b0 is A in the mapping, b2 is Start, b3 is dpad up.
    SDL_JoystickSetVirtualButton(stick, 0, 1);
    SDL_JoystickSetVirtualButton(stick, 2, 1);
    SDL_JoystickSetVirtualButton(stick, 3, 1);
    SDL_JoystickUpdate();

    pad.begin_frame();
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
        pad.handle_event(event);
    }
    CHECK(pad.pressed(rig::Button::A));
    CHECK(pad.pressed(rig::Button::Start));
    CHECK(pad.pressed(rig::Button::Up));
    CHECK_FALSE(pad.down(rig::Button::B));
    CHECK_FALSE(pad.down(rig::Button::Select));

    SDL_JoystickClose(stick);
}

TEST_CASE("SDL_GAMECONTROLLERCONFIG outranks the table")
{
    // The hint is read once, when the joystick subsystem comes up, so the GUID
    // is learned from a first device and the second subsystem is brought up
    // with the variable already set.
    std::string guid;
    {
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x000c);
        if (!device.ok()) {
            return;
        }
        guid = device.guid();
    }

    const std::string override_text = mapping(guid, "From The Environment");
    REQUIRE(SDL_setenv("SDL_GAMECONTROLLERCONFIG", override_text.c_str(), 1) ==
            0);
    {
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x000c);
        REQUIRE(device.ok());
        REQUIRE(device.guid() == guid);

        const std::string text = mapping(guid, "From The Table");
        const Table table(text, true);
        CHECK(SDL_IsGameController(device.index()));
        CHECK(rig::apply_mappings(table.table(), text) == 0);
        CHECK(mapping_name(device.index()) == "From The Environment");
    }
    ::unsetenv("SDL_GAMECONTROLLERCONFIG");
}

TEST_CASE("a line for a device with another name does not block the right one")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x000d);
    if (!device.ok()) {
        return;
    }
    // The same vendor, product and version, and a CRC of some other name: the
    // line a probe log from another firmware produces. SDL stores it with a
    // crc: field and will never use it for this device.
    const std::string other =
        mapping(device.guid_with_crc(0x1234), "Other Firmware");
    const std::string right = mapping(device.guid(), "Right Firmware");

    CHECK(rig::apply_mappings(no_table, other + "\n" + right + "\n") == 1);
    CHECK(SDL_IsGameController(device.index()));
    CHECK(mapping_name(device.index()) == "Right Firmware");

    // Not merely beaten by the right line: never given to SDL at all.
    CHECK_FALSE(sdl_holds("Other Firmware"));
}

TEST_CASE("a crc: field is a CRC too")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x000e);
    if (!device.ok()) {
        return;
    }
    const std::string other =
        mapping(device.guid(false), "Other Firmware") + "crc:1234,";
    const std::string right = mapping(device.guid(false), "Right Firmware");

    CHECK(rig::apply_mappings(no_table, other + "\n" + right + "\n") == 1);
    CHECK(mapping_name(device.index()) == "Right Firmware");
    CHECK_FALSE(sdl_holds("Other Firmware"));
}

TEST_CASE("a device whose version moved is still matched")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x000f);
    if (!device.ok()) {
        return;
    }
    const std::string text =
        mapping(device.guid_with_version(0x0105), "Older Version");

    CHECK(rig::apply_mappings(no_table, text) == 1);
    CHECK(SDL_IsGameController(device.index()));
}

TEST_CASE("an exact version is offered before one that only matches without it")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0010);
    if (!device.ok()) {
        return;
    }
    const std::string older =
        mapping(device.guid_with_version(0x0105), "Older Version");
    const std::string exact = mapping(device.guid(), "Exact Version");

    CHECK(rig::apply_mappings(no_table, older + "\n" + exact + "\n") == 1);
    CHECK(mapping_name(device.index()) == "Exact Version");
}

TEST_CASE("a line SDL declines does not end the search")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0011);
    if (!device.ok()) {
        return;
    }
    // SDL_GameControllerAddMapping returns 0 and stores nothing for a line
    // whose hint: is false. It is not a failure, and it is not a mapping.
    const std::string declined = mapping(device.guid(), "Declined") +
                                 "hint:WREEL_TEST_HINT_NOBODY_SETS_THIS,";
    const std::string right = mapping(device.guid(), "After The Declined One");

    CHECK(rig::apply_mappings(no_table, declined + "\n" + right + "\n") == 1);
    CHECK(mapping_name(device.index()) == "After The Declined One");
}

TEST_CASE("a line for another platform is skipped, one for this is not")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0012);
    if (!device.ok()) {
        return;
    }
    std::string windows = mapping(device.guid(), "Foreign");
    windows.replace(windows.find("platform:Linux"), 14, "platform:Windows");
    const std::string right = mapping(device.guid(), "This Platform");

    CHECK(rig::apply_mappings(no_table, windows + "\n" + right + "\n") == 1);
    CHECK(mapping_name(device.index()) == "This Platform");
}

TEST_CASE("a line with no platform field is kept")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0013);
    if (!device.ok()) {
        return;
    }
    std::string text = mapping(device.guid(), "No Platform");
    text.erase(text.find("platform:Linux,"));

    CHECK(rig::apply_mappings(no_table, text) == 1);
}

TEST_CASE("a byte order mark and indentation do not hide the first line")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0014);
    if (!device.ok()) {
        return;
    }
    const std::string text =
        "\xEF\xBB\xBF" + std::string("  \t") + mapping(device.guid(), "BOM");

    CHECK(rig::apply_mappings(no_table, text) == 1);
    CHECK(mapping_name(device.index()) == "BOM");
}

TEST_CASE("a line with no CRC above a line with the CRC: the CRC line wins")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0020);
    if (!device.ok()) {
        return;
    }
    const std::string generic = mapping(device.guid(false), "Generic");
    const std::string specific = mapping(device.guid(true), "Specific");

    CHECK(rig::apply_mappings(no_table, generic + "\n" + specific + "\n") == 1);
    CHECK(mapping_name(device.index()) == "Specific");
}

TEST_CASE("a corrected line appended below a wrong one replaces it")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0021);
    if (!device.ok()) {
        return;
    }
    const std::string wrong = mapping(device.guid(true), "Wrong");
    const std::string corrected = mapping(device.guid(true), "Corrected");

    CHECK(rig::apply_mappings(no_table, wrong + "\n" + corrected + "\n") == 1);
    CHECK(mapping_name(device.index()) == "Corrected");
    CHECK_FALSE(sdl_holds("Wrong"));
}

TEST_CASE("a corrected line with no CRC replaces a wrong one with none")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);
    const VirtualDevice device(0x0022);
    if (!device.ok()) {
        return;
    }
    const std::string wrong = mapping(device.guid(false), "Wrong");
    const std::string corrected = mapping(device.guid(false), "Corrected");

    CHECK(rig::apply_mappings(no_table, wrong + "\n" + corrected + "\n") == 1);
    CHECK(mapping_name(device.index()) == "Corrected");
}

TEST_CASE("duplicate lines: rig chooses what SDL chooses")
{
    const Subsystem sdl;
    REQUIRE(sdl.ok);

    struct Scenario {
        std::vector<Line> lines;
        const char* expected; // what SDL 2.32 does, where it is not odd
    };
    const Scenario scenarios[] = {
        {{{false, "A"}, {true, "B"}}, "B"},
        {{{true, "A"}, {false, "B"}}, "A"},
        {{{false, "A"}, {false, "B"}}, "B"},
        {{{true, "A"}, {true, "B"}}, "B"},
        {{{true, "A"}, {false, "B"}, {true, "C"}}, "C"},
        {{{false, "A"}, {true, "B"}, {false, "C"}}, "B"},
        {{{false, "A"}, {false, "B"}, {true, "C"}, {true, "D"}}, nullptr},
        {{{false, "A"}, {true, "B"}, {true, "C"}}, nullptr},
    };

    Uint16 product = 0x0100;
    for (const Scenario& scenario : scenarios) {
        const VirtualDevice probe(product);
        if (!probe.ok()) {
            return;
        }
        const Choice choice = choose(scenario.lines, product);
        std::string lines;
        for (const Line& line : scenario.lines) {
            lines += line.crc ? "crc:" : "none:";
            lines += line.label;
            lines += " ";
        }
        INFO("lines: " << lines);
        CHECK(choice.rig == choice.sdl);
        if (scenario.expected) {
            CHECK(choice.sdl == scenario.expected);
        }
        product = static_cast<Uint16>(product + 4);
    }
}

TEST_CASE("the route named for a mapping is the one SDL uses")
{
    // SDL_GAMECONTROLLERCONFIG is read once, when the joystick subsystem comes
    // up, so the GUID is learned from a first device.
    std::string guid_with_crc;
    std::string guid_without_crc;
    {
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x0030);
        if (!device.ok()) {
            return;
        }
        guid_with_crc = device.guid(true);
        guid_without_crc = device.guid(false);
    }

    SUBCASE("a line of the hint, nothing else")
    {
        REQUIRE(SDL_setenv("SDL_GAMECONTROLLERCONFIG",
                           mapping(guid_without_crc, "From The Hint").c_str(),
                           1) == 0);
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x0030);
        REQUIRE(device.ok());
        REQUIRE(mapping_name(device.index()) == "From The Hint");

        const LogCapture log;
        CHECK(rig::apply_mappings(no_table, "") == 0);
        CHECK(log.names_route("SDL_GAMECONTROLLERCONFIG"));
    }

    SUBCASE("a hint line with no CRC, and an API line with the CRC")
    {
        REQUIRE(SDL_setenv("SDL_GAMECONTROLLERCONFIG",
                           mapping(guid_without_crc, "From The Hint").c_str(),
                           1) == 0);
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x0030);
        REQUIRE(device.ok());
        REQUIRE(SDL_GameControllerAddMapping(
                    mapping(guid_with_crc, "From The Database").c_str()) >= 0);
        // SDL prefers the line with the CRC to the hint's, whatever the
        // priorities.
        REQUIRE(mapping_name(device.index()) == "From The Database");

        const LogCapture log;
        CHECK(rig::apply_mappings(no_table, "") == 0);
        CHECK_FALSE(log.names_route("SDL_GAMECONTROLLERCONFIG"));
        CHECK(
            log.names_route("SDL's database or SDL_GAMECONTROLLERCONFIG_FILE"));
    }

    SUBCASE("no hint, a line of the database")
    {
        ::unsetenv("SDL_GAMECONTROLLERCONFIG");
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice device(0x0030);
        REQUIRE(device.ok());
        REQUIRE(SDL_GameControllerAddMapping(
                    mapping(guid_with_crc, "From The Database").c_str()) >= 0);

        const LogCapture log;
        CHECK(rig::apply_mappings(no_table, "") == 0);
        CHECK(
            log.names_route("SDL's database or SDL_GAMECONTROLLERCONFIG_FILE"));
    }
    ::unsetenv("SDL_GAMECONTROLLERCONFIG");
}

TEST_CASE("a GUID is decoded as SDL decodes it, without calling SDL")
{
    struct Known {
        std::uint8_t bytes[16];
        rig::GuidInfo expected;
    };
    // The standard form: bus 3 (USB), CRC 0x2211, vendor 0x4433, product
    // 0x6655, version 0x8877.
    const Known standard = {{3, 0, 0x11, 0x22, 0x33, 0x44, 0, 0, 0x55, 0x66, 0,
                             0, 0x77, 0x88, 0, 0},
                            {0x4433, 0x6655, 0x8877, 0x2211}};
    // Virtual bus 0xFF, no CRC.
    const Known virtual_bus = {
        {0xFF, 0, 0, 0, 0x34, 0x12, 0, 0, 0x02, 0x00, 0, 0, 0x05, 0x01, 'v', 0},
        {0x1234, 0x0002, 0x0105, 0}};
    // Bus below 0x20 with a name where vendor and product would be: the CRC is
    // all there is.
    const Known named = {
        {5, 0, 0xcd, 0xab, 'N', 'a', 'm', 'e', 0, 0, 0, 0, 0, 0, 0, 0},
        {0, 0, 0, 0xabcd}};
    // Bus 0x20 and up, and a bus wider than one byte: nothing.
    const Known high_bus = {{0x20, 0, 0x11, 0x22, 0x33, 0x44, 0, 0, 0x55, 0x66,
                             0, 0, 0x77, 0x88, 0, 0},
                            {0, 0, 0, 0}};
    const Known wide_bus = {{3, 1, 0x11, 0x22, 0x33, 0x44, 0, 0, 0x55, 0x66, 0,
                             0, 0x77, 0x88, 0, 0},
                            {0, 0, 0, 0}};
    // Bus 0xFF is the only one above 0x1f that carries anything.
    const Known not_virtual = {{0xFE, 0, 0x11, 0x22, 0x33, 0x44, 0, 0, 0x55,
                                0x66, 0, 0, 0x77, 0x88, 0, 0},
                               {0, 0, 0, 0}};

    for (const Known* known : {&standard, &virtual_bus, &named, &high_bus,
                               &wide_bus, &not_virtual}) {
        const rig::GuidInfo info = rig::decode_guid(known->bytes);
        CHECK(info.vendor == known->expected.vendor);
        CHECK(info.product == known->expected.product);
        CHECK(info.version == known->expected.version);
        CHECK(info.crc == known->expected.crc);
    }
}

#if SDL_VERSION_ATLEAST(2, 26, 0)
TEST_CASE("the local GUID decode agrees with SDL_GetJoystickGUIDInfo")
{
    const auto agree = [](const SDL_JoystickGUID& guid) {
        Uint16 vendor = 0xdead;
        Uint16 product = 0xdead;
        Uint16 version = 0xdead;
        Uint16 crc = 0xdead;
        SDL_GetJoystickGUIDInfo(guid, &vendor, &product, &version, &crc);
        const rig::GuidInfo info = rig::decode_guid(guid.data);
        CHECK(info.vendor == vendor);
        CHECK(info.product == product);
        CHECK(info.version == version);
        CHECK(info.crc == crc);
    };

    SUBCASE("the GUIDs of virtual joysticks")
    {
        const Subsystem sdl;
        REQUIRE(sdl.ok);
        const VirtualDevice first(0x0040);
        const VirtualDevice second(0x0041);
        if (!first.ok()) {
            return;
        }
        agree(SDL_JoystickGetDeviceGUID(first.index()));
        agree(SDL_JoystickGetDeviceGUID(second.index()));
    }

    SUBCASE("GUIDs written by hand, and a spread of the rest")
    {
        const std::uint16_t buses[] = {0x00, 0x03, 0x05, 0x1f,  0x20,
                                       0x21, 0xfe, 0xff, 0x100, 0x0301};
        const std::uint16_t words[] = {0x0000, 0x0001, 0x1234, 0xffff};
        for (const std::uint16_t bus : buses) {
            for (const std::uint16_t crc : words) {
                for (const std::uint16_t reserved : words) {
                    for (const std::uint16_t vendor : words) {
                        SDL_JoystickGUID guid;
                        SDL_zero(guid);
                        const std::uint16_t fields[8] = {
                            bus,    crc,      vendor, reserved,
                            0x5678, reserved, 0x9abc, 0x6876};
                        for (int i = 0; i < 8; ++i) {
                            guid.data[2 * i] = fields[i] & 0xff;
                            guid.data[2 * i + 1] = fields[i] >> 8;
                        }
                        INFO("bus " << bus << " crc " << crc << " vendor "
                                    << vendor << " reserved " << reserved);
                        agree(guid);
                    }
                }
            }
        }
    }
}
#endif
