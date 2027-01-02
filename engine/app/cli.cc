#include <agnus/app/cli.hpp>

#include <cstdio>

#include <agnus/util/number.hpp>

namespace app
{

bool parse_int(const char* program, const char* option, const char* text,
               int& out)
{
    if (!util::from_string(text, out)) {
        std::printf("%s: %s expects an integer, got '%s'\n", program, option,
                    text);
        return false;
    }
    return true;
}

bool parse_int_in(const char* program, const char* option, const char* text,
                  int lo, int hi, int& out)
{
    int value = 0;
    if (!parse_int(program, option, text, value)) {
        return false;
    }
    if (value < lo || value > hi) {
        std::printf("%s: %s is %d to %d, got %d\n", program, option, lo, hi,
                    value);
        return false;
    }
    out = value;
    return true;
}

bool parse_seconds(const char* program, const char* text, double& out)
{
    if (!util::from_string(text, out)) {
        std::printf("%s: --seconds expects a number, got '%s'\n", program,
                    text);
        return false;
    }
    return true;
}

void report_unrecognised(const char* program, const char* arg)
{
    std::printf("%s: unrecognised argument '%s'\n", program, arg);
}

} // namespace app
