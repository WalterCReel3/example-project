#pragma once

// Command-line values. Which options exist is per-demo; these turn the text
// after one into a number. Each prints "<program>: <message>" to stdout, leaves
// `out` untouched on failure and returns false; the caller exits 2.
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
