#include <agnus/app/frame_stats.hpp>

#include <algorithm>

#include <agnus/util/logging.hpp>

namespace app
{

namespace
{

// Frames per second for a mean frame time in milliseconds; 0 for a mean of 0.
double fps_from_ms(double ms)
{
    return ms > 0.0 ? 1000.0 / ms : 0.0;
}

} // namespace

double mean_frame_ms(const rig::FrameTiming& timing)
{
    if (timing.frames() < 2) {
        return 0.0;
    }
    return 1000.0 * timing.elapsed() / static_cast<double>(timing.frames() - 1);
}

void log_frame_summary(const char* program, const rig::FrameClock& clock)
{
    util::log_info("%s: %llu frames, %.1f fps mean, %.1f fps recent", program,
                   static_cast<unsigned long long>(clock.frames()),
                   fps_from_ms(mean_frame_ms(clock.timing())), clock.fps());
}

void TileStats::add(int drawn)
{
    total += drawn;
    min = min < 0 ? drawn : std::min(min, drawn);
    max = std::max(max, drawn);
}

TilemapCost log_tilemap_summary(const char* program, const TileStats& tiles,
                                double tilemap_seconds,
                                const rig::FrameClock& clock, int layers,
                                int view_width, int view_height)
{
    const double frames = static_cast<double>(clock.frames());

    TilemapCost cost;
    cost.per_frame = static_cast<double>(tiles.total) / frames;
    cost.frame_ms = mean_frame_ms(clock.timing());
    cost.fps = fps_from_ms(cost.frame_ms);
    cost.tilemap_ms = 1000.0 * tilemap_seconds / frames;
    cost.us_per_tile =
        cost.per_frame > 0.0 ? cost.tilemap_ms * 1000.0 / cost.per_frame : 0.0;

    util::log_info("%s: tilemap %d layers, %.0f tiles/frame (min %d, max %d "
                   "over a %dx%d target), %.3f ms/frame of which %.3f ms is "
                   "the tilemap, %.2f us/tile",
                   program, layers, cost.per_frame, tiles.min, tiles.max,
                   view_width, view_height, cost.frame_ms, cost.tilemap_ms,
                   cost.us_per_tile);
    return cost;
}

} // namespace app
