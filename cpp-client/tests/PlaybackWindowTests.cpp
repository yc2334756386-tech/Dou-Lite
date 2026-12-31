#include "PlaybackResources.hpp"
#include <cassert>
#include <memory>
#include <string>
#include <vector>

int main() {
    using namespace douglass;
    const auto empty = PlaybackWindow::around(0, 0);
    assert(empty.first == 0 && empty.end == 0);
    const auto start = PlaybackWindow::around(0, 12);
    assert(start.first == 0 && start.end == 3);
    const auto forward = PlaybackWindow::around(7, 12);
    assert(forward.first == 2 && forward.end == 10);
    const auto backward = PlaybackWindow::around(6, 12);
    assert(backward.first == 1 && backward.end == 9);
    const auto end = PlaybackWindow::around(11, 12);
    assert(end.first == 6 && end.end == 12);

    PlaybackResourcePool pool;
    std::vector<std::string> works;
    for (auto row = forward.first; row < forward.end; ++row) {
        const auto work = std::to_string(row);
        const auto admission = pool.insert(work, work, std::make_shared<PreparedPlaybackState>());
        assert(admission.id && admission.retired.empty());
        works.push_back(work);
    }
    assert(pool.find("2") && pool.counts().total == PlaybackWindow::capacity);
    works.pop_back();
    works.insert(works.begin(), "1");
    const auto retired = pool.retainWindow(works);
    assert(retired.size() == 1 && !pool.find("9"));
    const auto backfill = pool.insert("1", "1", std::make_shared<PreparedPlaybackState>());
    assert(backfill.retired.empty() && pool.find("1") && pool.find("2"));
    assert(pool.counts().total == PlaybackWindow::capacity);
    assert(pool.trimIdle().size() == PlaybackWindow::capacity);
}
