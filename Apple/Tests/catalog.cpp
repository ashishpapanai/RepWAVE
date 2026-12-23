#include "../Phone/Catalog.hpp"
#include <cassert>
#include <set>
#include <iostream>

int main() {
    using namespace catalog;
    std::set<std::string> names;
    for (auto &e : entries) {
        assert(names.insert(e.name).second);
        assert(e.name.size() <= 60 && !e.cue.empty() && e.cue.size() <= 240);
        assert((e.name + e.cue).find_first_of("\"\\\r\n\t") == std::string::npos);
        auto hits = find(e.name);
        assert(std::find(hits.begin(), hits.end(), &e) != hits.end());
    }
    for(auto &e : expanded) { auto hits=find(e.name); assert(hits.size()==1 && hits.front()->name==e.name); }
    for (auto e : find("cable row")) assert(has(e->tags,"cable") && has(e->tags,"row"));
    assert(!find("cable row").empty());
    auto single = [](std::string q, std::string expected) {
        auto hits = catalog::find(q);
        assert(hits.size() == 1 && hits.front()->name == expected);
    };
    single("A standing arm exercise with a resistance band", "Standing band curl");
    single("a dumbbell row for a small space", "Bent-over dumbbell row");
    single("rear delts with dumbbells without a bench", "Dumbbell reverse fly");
    single("squats with no equipment", "Bodyweight squat");
    single("dumbbell chest press without a bench", "Dumbbell floor press");
    assert(find("standing dumbbell shoulder exercise").size() > 1);
    for (auto q : {"kettlebell bench machine","cable goblet band","unicorn","knee pain squat","no dumbbells dumbbell curl","band only"})
        assert(find(q).empty());
    std::cout << std::size(expanded) << " catalog titles and " << names.size() << " priority templates checked\n";
}
