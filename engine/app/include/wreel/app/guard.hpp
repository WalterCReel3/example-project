#pragma once

#include <exception>

namespace app
{

// Where a failure is reported besides the log. The sprites and orchard demos
// are run over SSH with the log on the device, so they also print it.
enum class Echo { LogOnly, LogAndPrint };

// Logs "<program>: <what>" at error level, and prints the same line to stdout
// for Echo::LogAndPrint.
void report_failure(const char* program, const char* what, Echo echo);

// Runs a demo's body and turns an exception into exit status 1. The body
// returns whether it succeeded (true is status 0), so "the screenshot could not
// be written" and "it threw" leave the same way.
//
//     const app::LogSession log("coppers");
//     return app::run_guarded("coppers", [&] {
//         coppers::Demo demo(options);
//         demo.run();
//         return true;
//     });
template<class Body>
int run_guarded(const char* program, Body&& body, Echo echo = Echo::LogOnly)
{
    try {
        return body() ? 0 : 1;
    } catch (const std::exception& e) {
        report_failure(program, e.what(), echo);
        return 1;
    }
}

} // namespace app
