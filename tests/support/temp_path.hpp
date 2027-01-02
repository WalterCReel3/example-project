// Where a test may write a scratch file.
//
// $TMPDIR when it is set and non-empty, otherwise /tmp. A sandboxed session
// mounts /tmp read-only and points TMPDIR at a writable directory, so a
// hard-coded /tmp/... makes every test that saves a screenshot fail there for
// reasons that have nothing to do with the code under test.

#pragma once

#include <cstdlib>
#include <string>

namespace test
{

inline std::string temp_path(const std::string& name)
{
    const char* const dir = std::getenv("TMPDIR");
    std::string path = (dir != nullptr && dir[0] != '\0') ? dir : "/tmp";
    if (path.back() != '/') {
        path += '/';
    }
    return path + name;
}

} // namespace test
