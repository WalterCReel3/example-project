#include <wreel/app/frame_stats.hpp>

#include <algorithm>

#include <wreel/util/logging.hpp>

namespace app
{

double mean_frame_ms(const rig::FrameTiming& timing)
{
    if (timing.frames() < 2) {
        return 0.0;
    }
    return 1000.0 * timing.elapsed() / static_cast<double>(timing.frames() - 1);
}

double mean_frame_ms(const rig::FrameClock& clock)
{
    return mean_frame_ms(clock.timing());
}

double fps_from_ms(double ms)
{
    return ms > 0.0 ? 1000.0 / ms : 0.0;
}

void log_frame_summary(const char* program, const rig::FrameClock& clock)
{
    util::log_info("%s: %llu frames, %.1f fps mean, %.1f fps recent", program,
                   static_cast<unsigned long long>(clock.frames()),
                   fps_from_ms(mean_frame_ms(clock)), clock.fps());
}

void TileStats::add(int drawn)
{
    total += drawn;
    min = min < 0 ? drawn : std::min(min, drawn);
    max = std::max(max, drawn);
}

TilemapCost tilemap_cost(const TileStats& tiles, double tilemap_seconds,
                         const rig::FrameClock& clock)
{
    const double frames = static_cast<double>(clock.frames());

    TilemapCost cost;
    cost.per_frame = static_cast<double>(tiles.total) / frames;
    cost.frame_ms = mean_frame_ms(clock);
    cost.fps = fps_from_ms(cost.frame_ms);
    cost.tilemap_ms = 1000.0 * tilemap_seconds / frames;
    cost.us_per_tile =
        cost.per_frame > 0.0 ? cost.tilemap_ms * 1000.0 / cost.per_frame : 0.0;
    return cost;
}

void log_tilemap_summary(const char* program, const TilemapCost& cost,
                         const TileStats& tiles, int layers, int view_width,
                         int view_height)
{
    util::log_info("%s: tilemap %d layers, %.0f tiles/frame (min %d, max %d "
                   "over a %dx%d target), %.3f ms/frame of which %.3f ms is "
                   "the tilemap, %.2f us/tile",
                   program, layers, cost.per_frame, tiles.min, tiles.max,
                   view_width, view_height, cost.frame_ms, cost.tilemap_ms,
                   cost.us_per_tile);
}

} // namespace app
