#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>

namespace douglass {

// December 1 through December 25, 2026 in Asia/Shanghai.
inline constexpr std::int64_t ChristmasStart = 1796054400;
inline constexpr std::int64_t ChristmasEnd = 1798214400;
inline constexpr std::size_t ThemeImageByteLimit = 5 * 1024 * 1024;

inline constexpr double MaxSnowSlope = 0.12;

inline constexpr double snowSlopeForGravity(double horizontalGravity) {
    constexpr double deadZone = 0.035;
    const double magnitude = horizontalGravity < 0 ? -horizontalGravity : horizontalGravity;
    const double slope = std::clamp((magnitude - deadZone) * 0.24, 0.0, MaxSnowSlope);
    return horizontalGravity < 0 ? -slope : slope;
}

inline constexpr bool canAppendThemeImageBytes(std::size_t received, std::size_t incoming) {
    return received <= ThemeImageByteLimit && incoming <= ThemeImageByteLimit - received;
}

enum class ThemeKind { Default, Christmas, Spring, Custom };

struct SeasonalTheme {
    bool hat = false;
    int snow = 0;
    ThemeKind kind = ThemeKind::Default;
    bool operator==(const SeasonalTheme &) const = default;
};

inline constexpr SeasonalTheme activeTheme(double time, double start, double end, SeasonalTheme effects) {
    return time >= start && time < end ? effects : SeasonalTheme{};
}

}
