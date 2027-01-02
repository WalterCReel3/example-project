#include <agnus/rig/mappings.hpp>

// The table for every target that has no file of its own in this directory:
// empty, so rig::apply_mappings() adds nothing from it and the SDL database,
// the evdev automatic mapping and the field overrides are all there is.

namespace rig
{

MappingTable target_mappings()
{
    return {nullptr, 0};
}

} // namespace rig
