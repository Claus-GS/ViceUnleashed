#pragma once
#include "../steerfx.h"

#include <vector>

using namespace steerfx;

// A made-up driver: pelvis, chest, and for each side a collarbone, a helper, upper arm, a helper, forearm, a roll bone,
// hand, two fingers of two bones. The right arm is the left one's image, its bones' axes turned half round about FLIP.
struct Man {
    std::vector<uint8_t> mem;
    std::vector<int> parent;
    std::vector<Place> local;
    int arm[2][4];  // collar, upper, fore, hand
    Wheel w{{0, 0.45f, 0.05f}, unit(Vec{0, -0.9f, 0.43f})};
    int add(int p, Vec t, Quat q = {}) { parent.push_back(p), local.push_back({q, t}); return int(parent.size()) - 1; }
    Bones bones() { return {mem.data(), int(parent.size())}; }
    Place object(int b) { return parent[size_t(b)] < 0 ? local[size_t(b)] : object(parent[size_t(b)]) * local[size_t(b)]; }
    void put() {
        mem.assign(Bones::kSize * (2 * parent.size() + 1), 0);
        const Bones s = bones();
        for (int b = 0; b < s.n; b++) Bones::write(s.local(b), local[size_t(b)]), Bones::write(s.object(b), object(b));
    }
    explicit Man(Quat flip = {0, 1, 0, 0}) {
        add(-1, {0, 0, 0});
        add(0, {0, 0.02f, 0.45f}, about({1, 0, 0}, 0.2f));
        for (int k = 0; k < 2; k++) {
            if (k) {
                const int first = arm[0][0], n = int(parent.size()) - first;
                for (int b = first; b < first + n; b++) {
                    const Place o = object(b);
                    const Place me{Quat{o.q.x, -o.q.y, -o.q.z, o.q.w} * flip, {-o.t.x, o.t.y, o.t.z}};
                    const int up = parent[size_t(b)] < first ? parent[size_t(b)] : parent[size_t(b)] + n;
                    const Place l = inverse(object(up)) * me;
                    add(up, l.t, l.q);
                }
                for (int i = 0; i < 4; i++) arm[1][i] = arm[0][i] + n;
                break;
            }
            const float x = -1;
            const int c = add(1, {x * 0.08f, 0, 0}, about({0, 0, 1}, x * 0.3f));
            add(c, {x * 0.12f, 0.02f, 0.01f});
            const Place cw = object(c);
            // the hand wanted on the rim at 80 degrees, the arm bent to it by hand
            const Vec grip = w.middle + turn(w.spun(x * 80 * kDeg), w.up() * 0.19f);
            const Vec wrist = grip + w.axis * 0.03f + Vec{0, -0.07f, 0};
            const Vec sh = cw.t + turn(cw.q, {x * 0.11f, 0, 0});
            const Vec dir = unit(wrist - sh);
            const float reach = length(wrist - sh), l = 0.29f;
            const Vec side = unit(Vec{x * 0.5f, -0.3f, -1} - dir * dot(Vec{x * 0.5f, -0.3f, -1}, dir));
            const Vec el = sh + dir * (reach / 2) + side * std::sqrt(std::max(0.f, l * l - reach * reach / 4));
            const auto rel = [&](Place up, Place p) { return inverse(up) * p; };
            const Place uo{arc({1, 0, 0}, unit(el - sh)), sh}, fo{arc({1, 0, 0}, unit(wrist - el)), el};
            const Place ho{fo.q, wrist};
            Place r = rel(cw, uo);
            const int u = add(c, r.t, r.q);
            add(u, {0.15f, 0, 0});
            r = rel(uo, fo);
            const int f = add(u, r.t, r.q);
            add(f, {0.2f, 0, 0});
            r = rel(fo, ho);
            const int h = add(f, r.t, r.q);
            for (float s : {-0.02f, 0.02f}) {
                r = rel(ho, {ho.q, grip + Vec{s, 0, 0}});
                const int a = add(h, r.t * 0.6f);
                add(a, r.t * 0.4f);
            }
            arm[k][0] = c, arm[k][1] = u, arm[k][2] = f, arm[k][3] = h;
        }
        put();
    }
};

