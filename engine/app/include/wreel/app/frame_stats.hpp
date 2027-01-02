#pragma once

#include <wreel/rig/timing.hpp>

namespace app
{

// Mean milliseconds per frame over a whole run, or 0 before there is an
// interval to measure.
//
// FrameTiming::elapsed() accumulates the clamped deltas, and there is one delta
// per frame *boundary*: the first advance() establishes the origin and
// contributes zero, so N frames carry N-1 measured intervals. Dividing by
// frames() instead reports a cost too low by 1/N, invisible over a long run and
// wrong over a short one. fps() is no substitute: it is an exponential moving
// average, which describes the last handful of frames and not the run.
double mean_frame_ms(const rig::FrameTiming& timing);

// "<program>: <n> frames, <x> fps mean, <y> fps recent", at info level.
void log_frame_summary(const char* program, const rig::FrameClock& clock);

// How many tiles a tilemap drew per frame, for a fill-rate figure. A tile
// count only means something against the target it was drawn into, so report
// it beside the view size.
struct TileStats {
    long long total = 0;
    int min = -1; // -1 until the first frame
    int max = -1;

    // Call once per frame with what TileMap::draw() returned.
    void add(int drawn);
};

// What a tilemap cost, from TileStats and the seconds spent inside
// TileMap::draw().
struct TilemapCost {
    double per_frame = 0.0;  // tiles drawn per frame
    double frame_ms = 0.0;   // mean_frame_ms()
    double fps = 0.0;        // from frame_ms
    double tilemap_ms = 0.0; // per frame, inside TileMap::draw()
    double us_per_tile = 0.0;
};

// Logs "<program>: tilemap <n> layers, ..." at info level and returns its
// figures, for whatever the demo appends to its own line. Needs
// clock.frames() > 0.
TilemapCost log_tilemap_summary(const char* program, const TileStats& tiles,
                                double tilemap_seconds,
                                const rig::FrameClock& clock, int layers,
                                int view_width, int view_height);

} // namespace app
