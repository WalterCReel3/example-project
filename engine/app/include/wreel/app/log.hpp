#pragma once

#include <string>

#include <wreel/util/logging.hpp>

namespace app
{

// Where a program's log goes: "<pref path>/<program>.log" under
// rig::pref_path(program), or an empty string if there is no writable
// directory — in which case logging stays on stderr rather than failing.
std::string log_path(const std::string& program);

// Opens the log file and sets the level for as long as it lives, and closes the
// file when it goes out of scope. Construct it after the command line is
// parsed and before anything that might throw, so a failure during setup is
// already logged somewhere, and declare it before run_guarded() so the file
// outlives the catch. Needs no video subsystem.
class LogSession
{
public:
    explicit LogSession(const std::string& program,
                        util::LogLevel level = util::LogInfo);
    ~LogSession();

    LogSession(const LogSession&) = delete;
    LogSession& operator=(const LogSession&) = delete;

    // Empty when logging stayed on stderr.
    const std::string& path() const { return path_; }

private:
    std::string path_;
};

} // namespace app
