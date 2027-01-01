// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// macOS Native FP64 Multi-Core Acceleration Module (Node-API + Apple GCD)
// Bit-exact with the 16-bit CPU / OpenCL FP64 pipeline (maxDiff == 0).

#include <node_api.h>
#include <dispatch/dispatch.h>
#include <sys/sysctl.h>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <algorithm>
#include <string>

#pragma STDC FP_CONTRACT OFF

namespace {

static inline uint16_t code16(double v) {
    if (v <= 0.0) return 0;
    if (v >= 65535.0) return 65535;
    return static_cast<uint16_t>(std::floor(v + 0.5));
}

static inline uint8_t code8(double v) {
    if (v <= 0.0) return 0;
    if (v >= 255.0) return 255;
    return static_cast<uint8_t>(std::floor(v + 0.5));
}

static inline double clamp01(double x) {
    return x < 0.0 ? 0.0 : (x > 1.0 ? 1.0 : x);
}

static inline double smoothCurve(double a, double b, double x) {
    double u = clamp01((x - a) / (b - a));
    return u * u * (3.0 - 2.0 * u);
}

static inline double blendPx(double b, double s, int mode) {
    if (mode == 1) return std::min(1.0, b + s);
    if (mode == 2) return s >= 1.0 ? (b > 0.0 ? 1.0 : 0.0) : std::min(1.0, b / (1.0 - s));
    if (mode == 3) return std::max(b, s);
    return 1.0 - (1.0 - b) * (1.0 - s);
}

template <typename T>
struct Slice {
    T* data = nullptr;
    size_t len = 0;
};

template <typename T>
static bool getTyped(napi_env env, napi_value val, Slice<T>& out, bool optional = false) {
    napi_valuetype t;
    if (napi_typeof(env, val, &t) != napi_ok) return false;
    if (optional && (t == napi_null || t == napi_undefined)) {
        out.data = nullptr;
        out.len = 0;
        return true;
    }
    bool isTA = false, isBuf = false;
    napi_is_typedarray(env, val, &isTA);
    if (isTA) {
        napi_typedarray_type taType;
        size_t length = 0, byteOffset = 0;
        void* data = nullptr;
        napi_value ab;
        if (napi_get_typedarray_info(env, val, &taType, &length, &data, &ab, &byteOffset) != napi_ok)
            return false;
        out.data = static_cast<T*>(data);
        out.len = length;
        return true;
    }
    napi_is_buffer(env, val, &isBuf);
    if (isBuf) {
        void* data = nullptr;
        size_t byteLen = 0;
        if (napi_get_buffer_info(env, val, &data, &byteLen) != napi_ok) return false;
        out.data = static_cast<T*>(data);
        out.len = byteLen / sizeof(T);
        return true;
    }
    return false;
}

static int32_t getInt(napi_env env, napi_value v) {
    int32_t out = 0;
    napi_get_value_int32(env, v, &out);
    return out;
}

static double getDouble(napi_env env, napi_value v) {
    double out = 0.0;
    napi_get_value_double(env, v, &out);
    return out;
}

static napi_value fnDeviceName(napi_env env, napi_callback_info) {
    char brand[256] = {0};
    size_t sz = sizeof(brand) - 1;
    std::string label = "Apple Silicon";
    if (sysctlbyname("machdep.cpu.brand_string", brand, &sz, nullptr, 0) == 0 && brand[0]) {
        label = brand;
    }
    label += " · Native FP64";
    napi_value res;
    napi_create_string_utf8(env, label.c_str(), label.size(), &res);
    return res;
}

// shrink(raw, zone, prot, u, v, out)
static napi_value fnShrink(napi_env env, napi_callback_info info) {
    size_t argc = 6;
    napi_value args[6];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    Slice<const uint16_t> raw, zone, prot;
    Slice<const float> u, v;
    Slice<uint16_t> out;
    if (argc < 6 || !getTyped(env, args[0], raw) || !getTyped(env, args[1], zone) ||
        !getTyped(env, args[2], prot) || !getTyped(env, args[3], u) ||
        !getTyped(env, args[4], v) || !getTyped(env, args[5], out)) {
        napi_throw_error(env, nullptr, "shrink: invalid arguments");
        return nullptr;
    }
    const size_t pixels = zone.len;
    const size_t chunk = 32768;
    const size_t blocks = (pixels + chunk - 1) / chunk;
    const uint16_t* rawP = raw.data;
    const uint16_t* zoneP = zone.data;
    const uint16_t* protP = prot.data;
    const float* uP = u.data;
    const float* vP = v.data;
    uint16_t* outP = out.data;

    dispatch_apply(blocks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t blk) {
        const size_t start = blk * chunk;
        const size_t end = std::min(pixels, start + chunk);
        for (size_t p = start; p < end; ++p) {
            const double z = zoneP[p] / 65535.0;
            const double q = protP[p] / 65535.0;
            const size_t j = p * 3;
            for (size_t c = 0; c < 3; ++c) {
                const uint16_t a = rawP[j + c];
                const double va = static_cast<double>(vP[a]);
                const double ua = static_cast<double>(uP[a]);
                outP[j + c] = code16(static_cast<double>(a) + q * (va + z * (ua - va) - static_cast<double>(a)));
            }
        }
    });
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

// boost(star, weights, out, width, height, core, keep, tight)
static napi_value fnBoost(napi_env env, napi_callback_info info) {
    size_t argc = 8;
    napi_value args[8];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    Slice<const uint16_t> src;
    Slice<const float> weights;
    Slice<uint16_t> out;
    if (argc < 8 || !getTyped(env, args[0], src) || !getTyped(env, args[1], weights) || !getTyped(env, args[2], out)) {
        napi_throw_error(env, nullptr, "boost: invalid arguments");
        return nullptr;
    }
    const int width = getInt(env, args[3]);
    const int height = getInt(env, args[4]);
    const double core = getDouble(env, args[5]);
    const double keep = getDouble(env, args[6]);
    const int tight = getInt(env, args[7]);
    const int taps = static_cast<int>(weights.len / 3);

    const uint16_t* a = src.data;
    const float* kd = weights.data;
    uint16_t* dst = out.data;

    const int rowsPerChunk = std::max(1, 32768 / std::max(1, width));
    const size_t blocks = (height + rowsPerChunk - 1) / rowsPerChunk;

    dispatch_apply(blocks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t blk) {
        const int y0 = static_cast<int>(blk) * rowsPerChunk;
        const int y1 = std::min(height, y0 + rowsPerChunk);
        for (int y = y0; y < y1; ++y) {
            for (int x = 0; x < width; ++x) {
                const size_t p = static_cast<size_t>(y) * width + x;
                const size_t j = p * 3;
                const uint16_t hi = std::max(a[j], std::max(a[j + 1], a[j + 2]));
                const double v = hi / 65535.0;
                if (tight) {
                    if (v > 0.0) {
                        const double focus = clamp01(core);
                        const double protect = clamp01(keep);
                        const double center = smoothCurve(0.12, 0.72, v);
                        const double kt = (0.18 + 0.39 * center + focus * (0.28 * center - 0.12 * (1.0 - center))) *
                                          (1.0 - protect * 0.72 * smoothCurve(0.36, 0.97, v));
                        dst[j] = code16(a[j] * kt);
                        dst[j + 1] = code16(a[j + 1] * kt);
                        dst[j + 2] = code16(a[j + 2] * kt);
                    } else {
                        dst[j] = dst[j + 1] = dst[j + 2] = 0;
                    }
                    continue;
                }
                const double base = std::min(1.0, core);
                double k = 1.0 - 0.74 * base;
                if (v > 0.1 && core > 0.0) {
                    double peak = static_cast<double>(hi);
                    for (int m = 0; m < 3 * taps; m += 3) {
                        const int xx = x + static_cast<int>(kd[m]);
                        const int yy = y + static_cast<int>(kd[m + 1]);
                        if (xx < 0 || yy < 0 || xx >= width || yy >= height) continue;
                        const size_t qj = (static_cast<size_t>(yy) * width + xx) * 3;
                        const double q = static_cast<double>(std::max(a[qj], std::max(a[qj + 1], a[qj + 2])));
                        const double wq = q * static_cast<double>(kd[m + 2]);
                        if (wq > peak) peak = wq;
                    }
                    const double focus = smoothCurve(0.54, 0.98, hi / peak) * smoothCurve(0.1, 0.32, v);
                    k = 1.0 + base * (0.95 * (1.0 - v) * focus - 0.74 * (1.0 - focus));
                    if (core > 1.0) {
                        const double z = smoothCurve(0.32, 0.88, hi / peak) * smoothCurve(0.1, 0.28, v);
                        const double b = clamp01(v * k);
                        k = (b + (1.0 - b) * (1.0 - std::exp(-2.2 * (core - 1.0) * z))) / v;
                    }
                }
                const uint16_t r = code16(a[j] * k);
                const uint16_t g = code16(a[j + 1] * k);
                const uint16_t b = code16(a[j + 2] * k);
                const double h = std::max(r, std::max(g, b)) / 65535.0;
                const double f = h > 0.55 ? 1.0 - keep * (h - 0.55 - 0.12 * (1.0 - std::exp(-((h - 0.55) / 0.12)))) / h : 1.0;
                dst[j] = code16(r * f);
                dst[j + 1] = code16(g * f);
                dst[j + 2] = code16(b * f);
            }
        }
    });
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

// compose(star, bg, mask, extra, halo, out, display, preSoft, preBoost, cap, screen, count, bmode, opacity, smode)
static napi_value fnCompose(napi_env env, napi_callback_info info) {
    size_t argc = 15;
    napi_value args[15];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    Slice<const uint16_t> star, bg, mask, extra, halo;
    Slice<uint16_t> out;
    Slice<uint8_t> display, preSoft, preBoost;
    if (argc < 15 || !getTyped(env, args[0], star) || !getTyped(env, args[1], bg, true) ||
        !getTyped(env, args[2], mask, true) || !getTyped(env, args[3], extra, true) ||
        !getTyped(env, args[4], halo, true) || !getTyped(env, args[5], out) ||
        !getTyped(env, args[6], display, true) || !getTyped(env, args[7], preSoft, true) ||
        !getTyped(env, args[8], preBoost, true)) {
        napi_throw_error(env, nullptr, "compose: invalid arguments");
        return nullptr;
    }
    const int cap = getInt(env, args[9]);
    const int screen = getInt(env, args[10]);
    const int count = getInt(env, args[11]);
    const int bmode = getInt(env, args[12]);
    const double opacity = getDouble(env, args[13]);
    const int smode = getInt(env, args[14]);

    const size_t total = star.len;
    const size_t chunk = 98304; // 32768 pixels * 3 channels
    const size_t blocks = (total + chunk - 1) / chunk;

    const uint16_t* starP = star.data;
    const uint16_t* bgP = bg.data;
    const uint16_t* maskP = mask.data;
    const uint16_t* extraP = extra.data;
    const uint16_t* haloP = halo.data;
    uint16_t* outP = out.data;
    uint8_t* dispP = display.data;
    uint8_t* preSoftP = preSoft.data;
    uint8_t* preBoostP = preBoost.data;

    dispatch_apply(blocks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t blk) {
        const size_t start = blk * chunk;
        const size_t end = std::min(total, start + chunk);
        for (size_t j = start; j < end; ++j) {
            const double raw = static_cast<double>(starP[j]);
            double b;
            if (screen < 0) {
                b = raw;
            } else if (screen == 1) {
                const double bgv = static_cast<double>(bgP[j]);
                b = std::floor(bgv + (65535.0 - bgv) * raw / 65535.0 + 0.5);
            } else if (screen == 0) {
                b = std::min(65535.0, raw + static_cast<double>(bgP[j]));
            } else if (screen == 2) {
                b = std::max(static_cast<double>(bgP[j]), raw);
            } else {
                b = std::floor(65535.0 * blendPx(bgP[j] / 65535.0, raw / 65535.0, 2) + 0.5);
            }
            if ((cap & 2) && preBoostP) preBoostP[j] = code8(b / 257.0);
            if (count > 0 && maskP && maskP[j / 3]) {
                const double s = extraP[j] / 65535.0;
                const double m = maskP[j / 3] * opacity / 65535.0;
                if (bmode == 0 && count == 2) {
                    b = std::floor(b + m * (65535.0 - b) * s * (2.0 - s) + 0.5);
                } else {
                    double t = b / 65535.0;
                    for (int i = 0; i < count; ++i) t = blendPx(t, s, bmode);
                    b = std::floor(b + m * (65535.0 * t - b) + 0.5);
                }
            }
            if ((cap & 1) && preSoftP) preSoftP[j] = code8(b / 257.0);
            if (smode >= 0 && haloP) {
                if (smode == 0) {
                    b = std::floor(b + (65535.0 - b) * static_cast<double>(haloP[j]) / 65535.0 + 0.5);
                } else {
                    b = std::floor(65535.0 * blendPx(b / 65535.0, haloP[j] / 65535.0, smode) + 0.5);
                }
            }
            outP[j] = code16(b);
            if (dispP) dispP[j] = code8(b / 257.0);
        }
    });
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

// blendHalo(base, halo, out, display, smode)
static napi_value fnBlendHalo(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value args[5];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    Slice<const uint16_t> base, halo;
    Slice<uint16_t> out;
    Slice<uint8_t> display;
    if (argc < 5 || !getTyped(env, args[0], base) || !getTyped(env, args[1], halo) ||
        !getTyped(env, args[2], out) || !getTyped(env, args[3], display, true)) {
        napi_throw_error(env, nullptr, "blendHalo: invalid arguments");
        return nullptr;
    }
    const int smode = getInt(env, args[4]);
    const size_t total = base.len;
    const size_t chunk = 98304;
    const size_t blocks = (total + chunk - 1) / chunk;
    const uint16_t* baseP = base.data;
    const uint16_t* haloP = halo.data;
    uint16_t* outP = out.data;
    uint8_t* dispP = display.data;

    dispatch_apply(blocks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t blk) {
        const size_t start = blk * chunk;
        const size_t end = std::min(total, start + chunk);
        for (size_t j = start; j < end; ++j) {
            double b = static_cast<double>(baseP[j]);
            if (smode >= 0) {
                if (smode == 0) {
                    b = std::floor(b + (65535.0 - b) * static_cast<double>(haloP[j]) / 65535.0 + 0.5);
                } else {
                    b = std::floor(65535.0 * blendPx(b / 65535.0, haloP[j] / 65535.0, smode) + 0.5);
                }
            }
            outP[j] = code16(b);
            if (dispP) dispP[j] = code8(b / 257.0);
        }
    });
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

// optical(meta, lut, begin, indices, out, width, height, columns)
static napi_value fnOptical(napi_env env, napi_callback_info info) {
    size_t argc = 8;
    napi_value args[8];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    Slice<const double> params;
    Slice<const float> lut;
    Slice<const int32_t> offset, stars;
    Slice<uint16_t> out;
    if (argc < 8 || !getTyped(env, args[0], params) || !getTyped(env, args[1], lut) ||
        !getTyped(env, args[2], offset) || !getTyped(env, args[3], stars) || !getTyped(env, args[4], out)) {
        napi_throw_error(env, nullptr, "optical: invalid arguments");
        return nullptr;
    }
    const int width = getInt(env, args[5]);
    const int height = getInt(env, args[6]);
    const int columns = getInt(env, args[7]);

    const double* paramsP = params.data;
    const float* lutP = lut.data;
    const int32_t* offsetP = offset.data;
    const int32_t* starsP = stars.data;
    uint16_t* outP = out.data;

    const int rowsPerChunk = std::max(1, 16384 / std::max(1, width));
    const size_t blocks = (height + rowsPerChunk - 1) / rowsPerChunk;

    dispatch_apply(blocks, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t blk) {
        const int y0 = static_cast<int>(blk) * rowsPerChunk;
        const int y1 = std::min(height, y0 + rowsPerChunk);
        for (int y = y0; y < y1; ++y) {
            const int cellRow = (y >> 5) * columns;
            for (int x = 0; x < width; ++x) {
                const int cell = cellRow + (x >> 5);
                float a = 0.0f, b = 0.0f, c = 0.0f;
                const int k0 = offsetP[cell];
                const int k1 = offsetP[cell + 1];
                for (int k = k0; k < k1; ++k) {
                    const int i = 6 * starsP[k];
                    const double dx = static_cast<double>(x) - paramsP[i];
                    const double dy = static_cast<double>(y) - paramsP[i + 1];
                    const double d2 = dx * dx + dy * dy;
                    if (d2 >= paramsP[i + 3]) continue;
                    const double t = std::sqrt(d2) / paramsP[i + 2] * 64.0;
                    int j = static_cast<int>(t);
                    const int n = static_cast<int>(paramsP[i + 5]);
                    if (j + 1 >= n) continue;
                    const double f = t - j;
                    j += static_cast<int>(paramsP[i + 4]);
                    const double r = static_cast<double>(lutP[j]) + f * (static_cast<double>(lutP[j + 1]) - static_cast<double>(lutP[j]));
                    j += n;
                    const double g = static_cast<double>(lutP[j]) + f * (static_cast<double>(lutP[j + 1]) - static_cast<double>(lutP[j]));
                    j += n;
                    const double z = static_cast<double>(lutP[j]) + f * (static_cast<double>(lutP[j + 1]) - static_cast<double>(lutP[j]));
                    a = static_cast<float>(static_cast<double>(a) + (1.0 - static_cast<double>(a)) * r);
                    b = static_cast<float>(static_cast<double>(b) + (1.0 - static_cast<double>(b)) * g);
                    c = static_cast<float>(static_cast<double>(c) + (1.0 - static_cast<double>(c)) * z);
                }
                const size_t dst = (static_cast<size_t>(y) * width + x) * 3;
                outP[dst] = code16(static_cast<double>(a) * 65535.0);
                outP[dst + 1] = code16(static_cast<double>(b) * 65535.0);
                outP[dst + 2] = code16(static_cast<double>(c) * 65535.0);
            }
        }
    });
    napi_value undef;
    napi_get_undefined(env, &undef);
    return undef;
}

static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor props[] = {
        { "deviceName", nullptr, fnDeviceName, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "shrink", nullptr, fnShrink, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "boost", nullptr, fnBoost, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "compose", nullptr, fnCompose, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "blendHalo", nullptr, fnBlendHalo, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "optical", nullptr, fnOptical, nullptr, nullptr, nullptr, napi_default, nullptr },
    };
    napi_define_properties(env, exports, sizeof(props) / sizeof(props[0]), props);
    return exports;
}

NAPI_MODULE(NODE_GYP_MODULE_NAME, Init)

} // namespace
