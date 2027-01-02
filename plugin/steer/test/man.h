#pragma once
#include "../steerfx.h"

#include <vector>

using namespace steerfx;

// A made-up driver, about as long in the arm and as big in the hand as a grown person: pelvis, chest, and for each side a
// collarbone, upper arm, forearm and hand with five fingers, and some of the small bones that lie beside them. He rests with
// his arms out and his palms down, as a skeleton does, and the game has him with his hands loosely at the wheel.
struct Man {
    std::vector<uint8_t> mem;
    std::vector<int> parent;
    std::vector<Place> rest;   // from its parent, as the skeleton rests
    std::vector<Place> local;  // and as the game has it
    std::vector<Vec> tip;      // where a bone ends, in its own axes (for a picture)
    int arm[2][4];             // collar, upper, fore, hand
    int finger[2][5][3];       // 0 the thumb
    Wheel w{{0.01f, 0.20f, 0.31f}, unit(Vec{0, -0.92f, 0.39f})};
    Ring ring() const { Ring r; r.w = w, r.radius = 0.185f; return r; }
    Bones bones() { return {mem.data(), int(parent.size())}; }
    Place object(int b) const { return parent[size_t(b)] < 0 ? local[size_t(b)] : object(parent[size_t(b)]) * local[size_t(b)]; }
    void put() {
        mem.assign(Bones::kSize * (2 * parent.size() + 1), 0);
        const Bones s = bones();
        for (int b = 0; b < s.n; b++) Bones::write(s.local(b), local[size_t(b)]), Bones::write(s.object(b), object(b));
    }
    struct Body {
        float upper = 0.285f, fore = 0.25f, hand = 1;  // m, m, 1: a man's
        Vec shoulder{0.17f, -0.33f, 0.33f};            // the right one's
        Quat axes;       // how the bones' own axes lie on them: nothing may depend on it
        bool metacarpals = true, tips = false;
    };
    Man() : Man(Body()) {}
    explicit Man(Body b) {
        std::vector<Place> stand;  // where each bone is as he rests
        const auto add = [&](int p, Vec at, Vec to, float roll) {
            const int me = int(parent.size());
            const Place o{unit(arc({1, 0, 0}, unit(to - at)) * about({1, 0, 0}, roll) * b.axes), at};
            parent.push_back(p), stand.push_back(o), rest.push_back(p < 0 ? o : inverse(stand[size_t(p)]) * o);
            tip.push_back(turn(conj(o.q), to - at));
            return me;
        };
        add(-1, {0, 0, 0}, {0, 0, 0.1f}, 0);
        add(0, {0, -0.25f, 0.2f}, {0, -0.3f, 0.4f}, 0);
        for (int k = 0; k < 2; k++) {
            const float x = k ? 1.f : -1.f, h = b.hand;
            const Vec sh{b.shoulder.x * x, b.shoulder.y, b.shoulder.z}, root{0.03f * x, b.shoulder.y + 0.02f, b.shoulder.z + 0.01f};
            const Vec el = sh + Vec{x * b.upper, 0, 0}, wr = el + Vec{x * b.fore, 0, 0};
            const auto at = [&](float l, float s, float n) { return wr + Vec{x * l, s, -n} * h; };
            const int c = add(1, root, sh, 0.3f), side = add(c, mix(root, sh, 0.7f), sh, 0);
            const int u = add(c, sh, el, 0.7f);
            add(u, mix(sh, el, 0.5f), el, 1.1f);
            const int f = add(u, el, wr, -0.4f);
            add(f, mix(el, wr, 0.45f), wr, 0.2f), add(f, mix(el, wr, 0.85f), wr, 2.2f);
            const int hand = add(f, wr, at(0.09f, 0, 0), 1.9f);
            (void)side;
            static const float kRoot[4][3] = {{0.022f, 0.012f, 0.002f}, {0.022f, 0.002f, 0}, {0.020f, -0.008f, 0}, {0.018f, -0.016f, 0.003f}};
            static const float kKnuckle[4][3] = {{0.092f, 0.026f, 0}, {0.094f, 0.004f, -0.002f}, {0.088f, -0.017f, 0}, {0.080f, -0.036f, 0.004f}};
            static const float kLong[4][3] = {{0.043f, 0.026f, 0.020f}, {0.047f, 0.030f, 0.021f}, {0.043f, 0.028f, 0.021f}, {0.034f, 0.020f, 0.018f}};
            static const float kFan[4] = {8 * kDeg, 1 * kDeg, -6 * kDeg, -14 * kDeg};
            const Vec t0{0.024f, 0.024f, 0.012f}, t1 = t0 + unit(Vec{0.68f, 0.62f, 0.38f}) * 0.045f, t2 = t1 + unit(Vec{0.75f, 0.6f, 0.28f}) * 0.033f, t3 = t2 + unit(Vec{0.8f, 0.5f, 0.3f}) * 0.026f;
            const Vec thumb[4] = {at(t0.x, t0.y, t0.z), at(t1.x, t1.y, t1.z), at(t2.x, t2.y, t2.z), at(t3.x, t3.y, t3.z)};
            for (int j = 0, p = hand; j < 3; j++) p = finger[k][0][j] = add(p, thumb[j], thumb[j + 1], 0.5f * float(j));
            if (b.tips) add(finger[k][0][2], thumb[3], thumb[3] + (thumb[3] - thumb[2]) * 0.1f, 0);
            for (int i = 0; i < 4; i++) {
                const Vec r = at(kRoot[i][0], kRoot[i][1], kRoot[i][2]);
                Vec q = at(kKnuckle[i][0], kKnuckle[i][1], kKnuckle[i][2]);
                int p = b.metacarpals ? add(hand, r, q, 0.1f * float(i)) : hand;
                for (int j = 0; j < 3; j++) {
                    const float a = float(8 + 6 * j) * kDeg;
                    const Vec to = q + Vec{x * std::cos(a) * std::cos(kFan[i]), std::cos(a) * std::sin(kFan[i]), -std::sin(a)} * (kLong[i][j] * h);
                    p = finger[k][i + 1][j] = add(p, q, to, float(i) + float(j));
                    add(p, mix(q, to, 0.1f) + Vec{0, 0, 0.004f}, to, 0.4f);  // (a small one on the joint)
                    q = to;
                }
                if (b.tips) add(p, q, q + Vec{x * 0.002f, 0, 0}, 0);
            }
            arm[k][0] = c, arm[k][1] = u, arm[k][2] = f, arm[k][3] = hand;
        }
        drive();
        put();
    }
    // As the game has him: the hands loosely at a quarter to three, half open. LOOSE: how far off the rim
    void drive(float loose = 0.01f, float at = 75 * kDeg) {
        local = rest;
        for (int k = 0; k < 2; k++) {
            const float x = k ? 1.f : -1.f;
            const int u = arm[k][1], f = arm[k][2], h = arm[k][3];
            const Ring r = ring();
            const Vec rim = r.point(x * at) + r.out(x * at) * loose;
            const Vec wrist = rim - unit(rim - object(u).t) * 0.085f + w.axis * 0.015f;
            const Place up = object(parent[size_t(u)]);
            const float l1 = length(rest[size_t(f)].t), l2 = length(rest[size_t(h)].t);
            const Vec sh = object(u).t;
            Vec pole;
            const Vec el = Arm::elbowOf(k, sh, wrist, l1, l2, 0.35f, &pole), n = unit(cross(pole, unit(wrist - sh)));
            const Vec a = unit(rest[size_t(f)].t), b = unit(rest[size_t(h)].t);
            // (the elbow bends about one axis of his own)
            const Vec hinge0 = unit(beside(turn(conj(rest[size_t(f)].q), unit(cross(a, std::fabs(a.y) < 0.9f ? Vec{0, 1, 0} : Vec{1, 0, 0}))), b));
            const Vec hinge1 = unit(beside(turn(rest[size_t(f)].q, hinge0), a));
            local[size_t(u)].q = conj(up.q) * frames(a, hinge1, unit(el - sh), n);
            local[size_t(f)].q = conj(object(u).q) * frames(b, hinge0, unit(wrist - el), n);
            // the hand: on with the arm, its palm to the wheel's middle
            const Place o = object(f);
            const Vec l = unit(wrist - el), s = unit(beside(Vec{0, 0.2f, 1}, l));
            Arm own;
            std::vector<int>& p = parent;
            own.find(k, int(p.size()), u, f, h, [&](int i) { return p[size_t(i)]; });
            own.study([&](int i) { return rest[own.bone[i]]; });
            local[size_t(h)].q = conj(o.q) * frames(own.along, own.thumb, l, s);
            for (int i = 0; i < 5; i++) for (int j = 0; j < 3; j++) {
                const int fb = finger[k][i][j];
                const Place hand = object(h), up_ = object(parent[size_t(fb)]);
                const Vec axis = turn(conj(up_.q) * hand.q, cross(own.along, own.palm));
                if (i) local[size_t(fb)].q = about(axis, 24 * kDeg) * local[size_t(fb)].q;
            }
        }
    }
};
