#include <wreel/app/log.hpp>

#include <wreel/rig/assets.hpp>

namespace app
{

namespace
{

std::string log_path(const std::string& program)
{
    const std::string pref = rig::pref_path(program);
    if (pref.empty()) {
        return std::string();
    }
    return pref + program + ".log";
}

} // namespace

LogSession::LogSession(const std::string& program, util::LogLevel level)
    : _path(log_path(program))
{
    if (!_path.empty()) {
        util::log_open_file(_path.c_str());
    }
    util::log_set_level(level);
}

LogSession::~LogSession()
{
    util::log_close_file();
}

} // namespace app
