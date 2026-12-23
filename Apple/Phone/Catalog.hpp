#pragma once
#include <algorithm>
#include <cctype>
#include <sstream>
#include <string>
#include <vector>

namespace catalog {
struct Exercise {
    std::string name, tags, cue;
};
inline const Exercise entries[] = {
    {"Bent-over dumbbell row","dumbbell row back lat standing pull","Hinge at the hips and draw your elbows toward your ribs."},
    {"Dumbbell reverse fly","dumbbell reverse rear delt shoulder back fly standing","Hinge forward and open your arms with a slight bend in your elbows."},
    {"Dumbbell lateral raise","dumbbell shoulder delt raise lateral standing","Lift with soft elbows and keep your shoulders relaxed."},
    {"Standing dumbbell press","dumbbell shoulder delt overhead press standing","Keep your ribs over your hips as you press overhead."},
    {"Dumbbell hammer curl","dumbbell arm biceps curl hammer standing","Keep palms facing each other and elbows close to your sides."},
    {"Dumbbell floor press","dumbbell chest triceps press floor","Lower slowly until your upper arms gently touch the floor."},
    {"Dumbbell bench press","dumbbell bench chest triceps press","Keep your feet planted and wrists stacked over your elbows."},
    {"Dumbbell goblet squat","dumbbell goblet squat leg quad glute standing","Hold the weight near your chest and keep both feet planted."},
    {"Dumbbell Romanian deadlift","dumbbell deadlift rdl leg hamstring glute standing","Push your hips back and keep the weights close to your legs."},
    {"Standing band curl","band biceps arm curl standing","Stand on the middle of an intact band and keep elbows close as you curl."},
    {"Band pull-apart","band pull back shoulder rear delt standing","Hold the band at chest height and draw your hands apart slowly."},
    {"Seated band row","band row back lat seated pull","Secure the band around your midfeet and draw your elbows back without rocking."},
    {"Band squat","band leg quad glute squat standing","With the band secured under both feet, keep knees tracking over toes."},
    {"Bodyweight squat","bodyweight leg quad glute squat standing","Keep your heels down and bend at the knees and hips together."},
    {"Reverse lunge","bodyweight leg quad glute reverse lunge standing","Step back and lower with control, keeping your front foot flat."},
    {"Glute bridge","bodyweight glute hamstring bridge floor","Press through your feet and lift your hips without arching your lower back."},
    {"Push-up","bodyweight chest triceps push floor","Keep your body in a straight line as you lower and press up."},
    {"Standing calf raise","bodyweight calf leg raise standing","Rise onto the balls of your feet and lower slowly."},
    {"Dead bug","bodyweight core abs dead bug floor","Keep your torso steady while slowly extending the opposite arm and leg."},
    {"Bird dog","bodyweight core bird dog back floor","From hands and knees, reach opposite limbs out while keeping hips level."},
    {"Kettlebell deadlift","kettlebell deadlift glute hamstring leg standing","Keep the bell between your feet and push the floor away as you stand."},
    {"Kettlebell goblet squat","kettlebell leg quad glute squat goblet standing","Hold the bell close to your chest and keep your feet planted."},
    {"Barbell bench press","barbell bench chest triceps press","Use safeties or a spotter and lower the bar under control."},
    {"Barbell bent-over row","barbell back lat row standing pull","Keep your trunk steady and draw the bar toward your lower ribs."}
};

inline const Exercise expanded[] = {
#include "Expanded.inc"
};

inline bool has(const std::string &tags, const std::string &word) {
    return (" " + tags + " ").find(" " + word + " ") != std::string::npos;
}

inline std::vector<const Exercise*> find(std::string query) {
    for (auto &e : entries) if (query == e.name) return {&e};
    for (auto &e : expanded) if (query == e.name) return {&e};
    for (char &c : query) {
        auto u = static_cast<unsigned char>(c);
        c = std::isalnum(u) ? char(std::tolower(u)) : ' ';
    }
    std::istringstream input(query);
    std::string required, excluded, word;
    bool negate = false, focus = false;
    while (input >> word) {
        if (has("exercise movement resistance small space workout please me show give my a for with an to in using at home the",word)) continue;
        if (has("injury injured pain painful rehab surgery medical pregnant", word)) return {};
        if (has("no without avoid excluding not",word)) { negate = true; continue; }
        if (negate && has("equipment weights gear",word)) {
            word = "bodyweight";
            negate = false;
        }
        if (word == "db") word = "dumbbell";
        if (word == "bicep") word = "biceps";
        if (word == "tricep") word = "triceps";
        if (word == "calves") word = "calf";
        if (word == "posterior") word = "rear";
        if (word == "deltoids" || word == "deltoid") word = "delt";
        if (word == "romanian") word = "rdl";
        if (word == "pushups" || word == "pushup") word = "push";
        if (word == "flies") word = "fly";
        if (word.size() > 2 && word.back() == 's' && !has("abs biceps triceps press",word)) word.pop_back();
        bool gear = has("band dumbbell kettlebell bench barbell bodyweight cable machine rack ball",word);
        bool position = has("seated standing floor",word);
        bool known = gear || position || has("plank burpee snatch swing dip pullup",word);
        for (auto &e : entries) known |= has(e.tags,word);
        if (!known) for (auto &e : expanded) if (has(e.tags,word)) { known = true; break; }
        if (!known) continue;
        if (!negate && !gear && !position) focus = true;
        (negate ? excluded : required) += word + " ";
        negate = false;
    }
    if (!focus || negate) return {};
    std::vector<const Exercise*> hits;
    auto collect = [&](const auto &list) {
    for (auto &e : list) {
        bool ok = true;
        std::istringstream must(required), banned(excluded);
        while (must >> word) ok &= has(e.tags,word);
        while (banned >> word) ok &= !has(e.tags,word);
        if (ok) hits.push_back(&e);
    }
    };
    collect(entries);
    if (hits.empty()) collect(expanded);
    return hits;
}
}
