#pragma once

#include <string>

#include <agnus/util/logging.hpp>

namespace app
{

// Opens "<pref path>/<program>.log" under rig::pref_path(program) and sets the
// level, and closes the file when it goes out of scope. Logging stays on stderr
// if there is no writable directory. Construct it after the command line is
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

    // The log file's path; empty when there was no directory to put it in.
    const std::string& path() const { return _path; }

private:
    std::string _path;
};

} // namespace app
