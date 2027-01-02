#pragma once

//============================================================================
//
// Command-line values
//
// The option loop itself stays in each demo: which options exist is per-demo.
// What repeats is turning the text after an option into a number and saying so
// when it is not one. Each function here prints to stdout as
// "<program>: <message>", leaves `out` untouched on failure, and returns false;
// the caller exits 2, which is the convention for every demo.
//
//     } else if (arg == "--fps" && i + 1 < argc) {
//         if (!app::parse_int("coppers", "--fps", argv[++i], options.fps)) {
//             return 2;
//         }
//
// Reporting the offending argument rather than taking a default is the point:
// a mistyped --fps that quietly became 0 looks like the option having no
// effect.
//
//============================================================================
namespace app
{

// "<program>: <option> expects an integer, got '<text>'"
bool parse_int(const char* program, const char* option, const char* text,
               int& out);

// parse_int, then a closed range. Fails with
// "<program>: <option> is <lo> to <hi>, got <n>" outside it. A 1-based option
// is checked as given and converted by the caller.
bool parse_int_in(const char* program, const char* option, const char* text,
                  int lo, int hi, int& out);

// For --seconds. "<program>: --seconds expects a number, got '<text>'"
bool parse_seconds(const char* program, const char* text, double& out);

// "<program>: unrecognised argument '<arg>'". The caller prints its usage, if
// it prints one, and exits 2.
void report_unrecognised(const char* program, const char* arg);

} // namespace app
