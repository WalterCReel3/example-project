#include <wreel/app/guard.hpp>

#include <cstdio>

#include <wreel/util/logging.hpp>

namespace app
{

void report_failure(const char* program, const char* what, Echo echo)
{
    util::log_error("%s: %s", program, what);
    if (echo == Echo::LogAndPrint) {
        std::printf("%s: %s\n", program, what);
    }
}

} // namespace app
