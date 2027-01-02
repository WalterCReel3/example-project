#include <wreel/app/log.hpp>

#include <wreel/rig/assets.hpp>

namespace app
{

std::string log_path(const std::string& program)
{
    const std::string pref = rig::pref_path(program);
    if (pref.empty()) {
        return std::string();
    }
    return pref + program + ".log";
}

LogSession::LogSession(const std::string& program, util::LogLevel level)
    : path_(log_path(program))
{
    if (!path_.empty()) {
        util::log_open_file(path_.c_str());
    }
    util::log_set_level(level);
}

LogSession::~LogSession()
{
    util::log_close_file();
}

} // namespace app
