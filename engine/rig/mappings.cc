#include <agnus/rig/mappings.hpp>

#include <SDL.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <utility>
#include <vector>

#include <agnus/rig/assets.hpp>
#include <agnus/util/logging.hpp>

namespace rig
{

GuidInfo decode_guid(const std::uint8_t (&data)[16])
{
    const auto word = [&data](std::size_t at) {
        return static_cast<std::uint16_t>(data[at] | (data[at + 1] << 8));
    };

    GuidInfo info = {0, 0, 0, 0};
    const std::uint16_t bus = word(0);
    if (bus < 0x20 || bus == 0xFF) {
        info.crc = word(2);
        if (word(6) == 0 && word(10) == 0) {
            info.vendor = word(4);
            info.product = word(8);
            info.version = word(12);
        }
    }
    return info;
}

namespace
{

constexpr std::size_t guid_text_size = 32;

// "crc:" is how SDL stores the name CRC of a mapping string, because it clears
// the CRC bytes of the GUID it keeps.
constexpr char crc_field[] = "crc:";
constexpr char platform_field[] = "platform:";

// A mapping string, read the way SDL reads it when SDL_GameControllerAddMapping
// stores it (SDL_PrivateAddMappingForGUID).
struct Candidate {
    std::string mapping;
    std::string route; // for the log: where this string came from

    // The GUID field with bytes 2-3, the name CRC, cleared.
    SDL_JoystickGUID guid;

    // A mapping that carries a CRC, in its GUID or in a crc: field, matches
    // only a device whose name has that CRC. One that carries none matches any.
    bool has_crc;
    Uint16 crc;
};

void clear_crc(SDL_JoystickGUID& guid)
{
    guid.data[2] = guid.data[3] = 0;
}

void clear_version(SDL_JoystickGUID& guid)
{
    guid.data[12] = guid.data[13] = 0;
}

// The GUID field of a mapping string: everything before the first comma, when
// that is exactly 32 hex digits. SDL also accepts "default" and "xinput" there;
// those name no device, so they never match.
bool has_guid(const std::string& mapping)
{
    if (mapping.find(',') != guid_text_size) {
        return false;
    }
    for (std::size_t i = 0; i < guid_text_size; ++i) {
        if (!std::isxdigit(static_cast<unsigned char>(mapping[i]))) {
            return false;
        }
    }
    return true;
}

bool is_special_guid(const std::string& mapping)
{
    std::string field = mapping.substr(0, mapping.find(','));
    for (char& c : field) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return field == "default" || field == "xinput";
}

bool parse(const std::string& mapping, const std::string& route,
           Candidate& candidate)
{
    if (!has_guid(mapping)) {
        return false;
    }
    candidate.mapping = mapping;
    candidate.route = route;
    candidate.guid = SDL_JoystickGetGUIDFromString(
        mapping.substr(0, guid_text_size).c_str());

    // The crc: field sits after the name, in what SDL calls the mapping proper.
    const std::size_t name_end = mapping.find(',', guid_text_size + 1);
    const char* const field =
        name_end == std::string::npos
            ? nullptr
            : std::strstr(mapping.c_str() + name_end, crc_field);

    // A CRC in the GUID wins over the field, as SDL has it.
    candidate.crc = decode_guid(candidate.guid.data).crc;
    candidate.has_crc = candidate.crc != 0;
    if (!candidate.has_crc && field) {
        candidate.has_crc = true;
        candidate.crc = static_cast<Uint16>(
            std::strtol(field + sizeof(crc_field) - 1, nullptr, 16));
    }
    clear_crc(candidate.guid);
    return true;
}

// Whether SDL would pick `candidate` for `device` in one pass of
// SDL_PrivateMatchControllerMappingForGUID.
bool matches_pass(const Candidate& candidate, SDL_JoystickGUID device,
                  bool match_version)
{
    const Uint16 device_crc = decode_guid(device.data).crc;
    clear_crc(device);

    SDL_JoystickGUID guid = candidate.guid;
    if (!match_version) {
        clear_version(device);
        clear_version(guid);
    }
    if (std::memcmp(device.data, guid.data, sizeof(guid.data)) != 0) {
        return false;
    }
    return !candidate.has_crc || candidate.crc == device_crc;
}

// Whether SDL, finding no mapping that matches `device` exactly, would try
// again with the version ignored (SDL_JoystickGUIDUsesVersion; the MFI
// exception does not arise on Linux).
bool uses_version(const SDL_JoystickGUID& device)
{
    const GuidInfo info = decode_guid(device.data);
    return info.vendor != 0 && info.product != 0;
}

std::string lowercase(const char* text)
{
    std::string result(text ? text : "");
    for (char& c : result) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return result;
}

// The platform field of a mapping string, lowercased, or empty when there is
// none.
std::string platform_of(const std::string& line)
{
    const std::size_t at = line.find(platform_field);
    if (at == std::string::npos) {
        return std::string();
    }
    const std::size_t begin = at + sizeof(platform_field) - 1;
    return lowercase(line.substr(begin, line.find(',', begin) - begin).c_str());
}

std::string clipped(const std::string& line)
{
    return line.size() > 48 ? line.substr(0, 48) + "..." : line;
}

// The mapping strings in `text`, one per line, in order. `what` names the
// source in the log. With `this_platform_only`, a line whose platform: field
// names another platform is dropped, as SDL's own file loader drops it; a line
// with no such field is kept.
//
// A leading UTF-8 byte order mark, indentation, CRLF, blank lines and '#'
// comments are all tolerated. A line with a comma but no 32-digit GUID before
// it is reported, because a person wrote it by hand and meant it to work.
std::vector<Candidate> parse_text(const std::string& text, const char* what,
                                  bool this_platform_only)
{
    static const char byte_order_mark[] = "\xEF\xBB\xBF";
    std::vector<Candidate> candidates;
    const std::string platform = lowercase(SDL_GetPlatform());

    std::size_t begin = text.compare(0, 3, byte_order_mark) == 0 ? 3 : 0;
    for (int number = 1; begin < text.size(); ++number) {
        std::size_t end = text.find('\n', begin);
        if (end == std::string::npos) {
            end = text.size();
        }
        std::string line = text.substr(begin, end - begin);
        begin = end + 1;

        while (!line.empty() &&
               std::isspace(static_cast<unsigned char>(line.back()))) {
            line.pop_back();
        }
        std::size_t indent = 0;
        while (indent < line.size() &&
               std::isspace(static_cast<unsigned char>(line[indent]))) {
            ++indent;
        }
        line.erase(0, indent);
        if (line.empty() || line[0] == '#') {
            continue;
        }

        Candidate candidate;
        if (!parse(line, std::string(what) + ", line " + std::to_string(number),
                   candidate)) {
            if (line.find(',') != std::string::npos && !is_special_guid(line)) {
                util::log_warning("input: %s line %d has no 32-digit GUID "
                                  "before its first comma, skipped: %s",
                                  what, number, clipped(line).c_str());
            }
            continue;
        }
        if (this_platform_only) {
            const std::string line_platform = platform_of(line);
            if (!line_platform.empty() && line_platform != platform) {
                util::log_info("input: %s line %d is for platform %s, "
                               "skipped",
                               what, number, line_platform.c_str());
                continue;
            }
        }
        candidates.push_back(std::move(candidate));
    }
    return candidates;
}

// What SDL keeps of a mapping string, to compare two of them: the name and the
// fields, without the GUID, without the crc: field SDL adds when the GUID
// carried a CRC, and without trailing blanks.
std::string stored_form(const std::string& mapping)
{
    const std::size_t first = mapping.find(',');
    const std::size_t second =
        first == std::string::npos ? first : mapping.find(',', first + 1);
    if (second == std::string::npos) {
        return std::string();
    }
    std::string stored = mapping.substr(first + 1, second - first);
    std::string fields = mapping.substr(second + 1);
    const std::size_t at = fields.find(crc_field);
    if (at != std::string::npos) {
        const std::size_t end = fields.find(',', at);
        fields.erase(at, end == std::string::npos ? end : end + 1 - at);
    }
    stored += fields;
    while (!stored.empty() &&
           std::isspace(static_cast<unsigned char>(stored.back()))) {
        stored.pop_back();
    }
    return stored;
}

// Which route gave device `index` the mapping SDL uses for it, for the log. SDL
// reports the mapping itself, so that is compared with the lines of
// SDL_GAMECONTROLLERCONFIG; deciding which line SDL chose is left to SDL.
// Beyond the hint the only distinction available is the platform field: every
// entry of SDL's database and every line of a SDL_GAMECONTROLLERCONFIG_FILE has
// one, and a mapping SDL derives from the driver does not. No call separates
// the database from the automatic mapping.
const char* existing_route(int index)
{
    char* const mapping = SDL_GameControllerMappingForDeviceIndex(index);
    if (!mapping) {
        return "SDL's built-in database or its automatic mapping";
    }
    const std::string in_use = stored_form(mapping);
    const bool database = std::strstr(mapping, platform_field) != nullptr;
    SDL_free(mapping);

    const char* const hint = SDL_GetHint(SDL_HINT_GAMECONTROLLERCONFIG);
    if (hint) {
        for (const Candidate& candidate :
             parse_text(hint, "SDL_GAMECONTROLLERCONFIG", false)) {
            if (stored_form(candidate.mapping) == in_use) {
                return "SDL_GAMECONTROLLERCONFIG";
            }
        }
    }
    return database ? "SDL's database or SDL_GAMECONTROLLERCONFIG_FILE"
                    : "SDL's built-in database or its automatic mapping";
}

// The mappings SDL would hold after `candidates` were given to
// SDL_GameControllerAddMapping one by one, in the order SDL keeps them
// (SDL_PrivateAddMappingForGUID). A string with the GUID of one already held
// replaces it in place, unless one of them has a CRC and the other has none:
//
//   - a string that carries a CRC replaces a held one with the same CRC, and is
//     appended instead if a string with no CRC for that GUID comes first;
//   - a string with no CRC replaces the first held string with no CRC, unless a
//     held one carries a CRC of 0000, which it replaces.
//
// Every string comes from one source at one priority, so a replacement always
// goes ahead. Lines SDL would decline because of their hint: field are not
// known here and are kept.
std::vector<const Candidate*>
as_held_by_sdl(const std::vector<Candidate>& candidates)
{
    std::vector<const Candidate*> held;
    for (const Candidate& added : candidates) {
        std::size_t replaced = held.size();
        for (std::size_t i = 0; i < held.size(); ++i) {
            const Candidate& other = *held[i];
            if (std::memcmp(other.guid.data, added.guid.data,
                            sizeof(added.guid.data)) != 0) {
                continue;
            }
            if (other.has_crc) {
                if (other.crc == added.crc) {
                    replaced = i;
                    break;
                }
            } else if (added.crc != 0) {
                break;
            } else if (replaced == held.size()) {
                replaced = i;
            }
        }

        if (replaced < held.size()) {
            util::log_info("input: %s replaces %s: same GUID and CRC, and SDL "
                           "keeps the later line",
                           added.route.c_str(), held[replaced]->route.c_str());
            held[replaced] = &added;
        } else {
            const bool twin = std::any_of(
                held.begin(), held.end(), [&added](const Candidate* other) {
                    return std::memcmp(other->guid.data, added.guid.data,
                                       sizeof(added.guid.data)) == 0 &&
                           other->has_crc == added.has_crc &&
                           other->crc == added.crc;
                });
            if (twin) {
                util::log_info("input: %s repeats a line SDL already holds "
                               "and is not used: SDL finds the earlier one "
                               "first",
                               added.route.c_str());
            }
            held.push_back(&added);
        }
    }
    return held;
}

// What SDL would try for `device` from one source, in the order it would:
// strings that match the version exactly, then, if SDL would look further,
// those that match once it is ignored; within each, strings with a CRC before
// strings without (SDL_PrivateMatchControllerMappingForGUID returns the first
// of the former and keeps the first of the latter in reserve).
void add_offers(const std::vector<const Candidate*>& held,
                const SDL_JoystickGUID& device,
                std::vector<const Candidate*>& offers)
{
    for (const bool exact_version : {true, false}) {
        if (!exact_version && !uses_version(device)) {
            break;
        }
        for (const bool with_crc : {true, false}) {
            for (const Candidate* candidate : held) {
                if (candidate->has_crc == with_crc &&
                    matches_pass(*candidate, device, exact_version) &&
                    (exact_version ||
                     !matches_pass(*candidate, device, true))) {
                    offers.push_back(candidate);
                }
            }
        }
    }
}

} // namespace

std::string read_bundle_mappings()
{
    const std::string path = optional_asset_path("gamecontrollerdb.txt");
    size_t size = 0;
    void* data = SDL_LoadFile(path.c_str(), &size);
    if (!data) {
        return std::string();
    }
    const std::string text(static_cast<const char*>(data), size);
    SDL_free(data);
    util::log_info("input: read %u bytes of controller mappings from %s",
                   static_cast<unsigned>(size), path.c_str());
    return text;
}

int apply_mappings(const MappingTable& table, const std::string& bundle)
{
    const std::vector<Candidate> from_file =
        parse_text(bundle, "gamecontrollerdb.txt", true);

    std::vector<Candidate> from_table;
    for (std::size_t e = 0; e < table.count; ++e) {
        const MappingEntry& entry = table.entries[e];
        Candidate candidate;
        const std::string route =
            std::string("this build's table, ") +
            (entry.confirmed ? "confirmed"
                             : "UNCONFIRMED, verify on the device") +
            " (" + entry.source + ")";
        if (parse(entry.mapping, route, candidate)) {
            from_table.push_back(std::move(candidate));
        } else {
            util::log_warning("input: table entry %u has no 32-digit GUID, "
                              "skipped: %s",
                              static_cast<unsigned>(e),
                              clipped(entry.mapping).c_str());
        }
    }

    // The bundle's file is tried before the table: a person put it there on
    // purpose.
    const std::vector<const Candidate*> held_file = as_held_by_sdl(from_file);
    const std::vector<const Candidate*> held_table = as_held_by_sdl(from_table);

    int added = 0;
    const int count = SDL_NumJoysticks();
    for (int i = 0; i < count; ++i) {
        const SDL_JoystickGUID device = SDL_JoystickGetDeviceGUID(i);
        char guid[64] = {0};
        SDL_JoystickGetGUIDString(device, guid, sizeof(guid));
        const char* const name = SDL_JoystickNameForIndex(i);
        const char* const shown = name ? name : "unnamed";

        if (SDL_IsGameController(i)) {
            util::log_info("input: pad %d '%s' guid %s: mapping from %s", i,
                           shown, guid, existing_route(i));
            continue;
        }

        // Stops at the first string that makes SDL report a game controller,
        // not at the first it accepts: a string SDL stores for a device that
        // does not use it, or declines because of its hint: field, has not
        // given this device a mapping.
        std::vector<const Candidate*> offers;
        add_offers(held_file, device, offers);
        add_offers(held_table, device, offers);
        for (const Candidate* offer : offers) {
            util::log_info("input: pad %d '%s' guid %s: offering %s", i, shown,
                           guid, offer->route.c_str());
            if (SDL_GameControllerAddMapping(offer->mapping.c_str()) < 0) {
                util::log_warning("input: SDL rejected the mapping from %s: "
                                  "%s",
                                  offer->route.c_str(), SDL_GetError());
                continue;
            }
            if (SDL_IsGameController(i)) {
                util::log_info("input: pad %d '%s' guid %s: mapping from %s", i,
                               shown, guid, offer->route.c_str());
                ++added;
                break;
            }
        }

        if (offers.empty()) {
            util::log_info("input: pad %d '%s' guid %s: no mapping from any "
                           "route",
                           i, shown, guid);
        } else if (!SDL_IsGameController(i)) {
            util::log_warning("input: pad %d '%s' guid %s: offered %u "
                              "mapping(s), SDL still does not report a game "
                              "controller",
                              i, shown, guid,
                              static_cast<unsigned>(offers.size()));
        }
    }
    return added;
}

int apply_target_mappings()
{
    return apply_mappings(target_mappings(), read_bundle_mappings());
}

} // namespace rig
