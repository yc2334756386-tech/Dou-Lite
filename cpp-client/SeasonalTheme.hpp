#pragma once

#include <cstdint>

namespace douglass {

// December 1 through December 25, 2026 in Asia/Shanghai.
inline constexpr std::int64_t ChristmasStart = 1796054400;
inline constexpr std::int64_t ChristmasEnd = 1798214400;

struct SeasonalTheme {
    bool hat = false;
    int snow = 0;
    bool operator==(const SeasonalTheme &) const = default;
};

inline SeasonalTheme christmasTheme(double time, bool enabled, SeasonalTheme effects) {
    return enabled && time >= ChristmasStart && time < ChristmasEnd ? effects : SeasonalTheme{};
}

}
