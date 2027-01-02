#pragma once

#include <wreel/util/logging.hpp>

#include <cstdio>
#include <exception>

namespace app
{

// Where a failure is reported besides the log. The sprites and orchard demos
// are run over SSH with the log on the device, so they also print it.
enum class Echo { LogOnly, LogAndPrint };

// Runs a demo's body and turns an exception into exit status 1, logging
// "<program>: <what>" at error level and, for Echo::LogAndPrint, printing it.
// The body returns whether it succeeded (true is status 0), so "the screenshot
// could not be written" and "it threw" leave the same way.
template<class Body>
int run_guarded(const char* program, Body&& body, Echo echo = Echo::LogOnly)
{
    try {
        return body() ? 0 : 1;
    } catch (const std::exception& e) {
        util::log_error("%s: %s", program, e.what());
        if (echo == Echo::LogAndPrint) {
            std::printf("%s: %s\n", program, e.what());
        }
        return 1;
    }
}

} // namespace app
