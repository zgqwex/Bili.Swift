#ifndef CLibmpv_h
#define CLibmpv_h

#include <mpv/mpv.h>
#include <dlfcn.h>
#include <stdbool.h>

// Derive types from the vendored headers without emitting any link-time
// references. Never expose a partially resolved table to Swift.
#define BILI_MPV_API(X) \
    X(create) X(initialize) X(terminate_destroy) X(set_option) X(set_option_string) \
    X(command_async) X(set_property_string) X(observe_property) X(request_log_messages) \
    X(wait_event) X(set_wakeup_callback) X(error_string) X(get_property) \
    X(render_context_create) X(render_context_free) X(render_context_set_update_callback) \
    X(render_context_update) X(render_context_render)

typedef struct {
#define BILI_FIELD(name) __typeof__(&mpv_##name) name;
    BILI_MPV_API(BILI_FIELD)
#undef BILI_FIELD
} BiliMPVFunctions;

static inline bool bili_load_mpv(const char *path, BiliMPVFunctions *out) {
    void *lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!lib) return false;
    BiliMPVFunctions api;
#define BILI_LOOKUP(name) \
    api.name = (__typeof__(api.name))dlsym(lib, "mpv_" #name); \
    if (!api.name) { dlclose(lib); return false; }
    BILI_MPV_API(BILI_LOOKUP)
#undef BILI_LOOKUP
    *out = api;
    return true; // The immutable table is retained for the lifetime of the process.
}
#undef BILI_MPV_API

// The bundled macOS build disables OpenGL. Its Vulkan output owns a separate
// NSWindow. libmpv's buffer API is the embeddable backend in this build.
static inline int bili_create_renderer(BiliMPVFunctions api, mpv_handle *handle,
                                       mpv_render_context **context) {
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, (void *)MPV_RENDER_API_TYPE_SW},
        {0}
    };
    return api.render_context_create(context, handle, params);
}

static inline int bili_render_frame(BiliMPVFunctions api, mpv_render_context *context,
                                    int width, int height, size_t stride, void *buffer) {
    int size[] = {width, height};
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size},
        {MPV_RENDER_PARAM_SW_FORMAT, (void *)"bgr0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride},
        {MPV_RENDER_PARAM_SW_POINTER, buffer},
        {0}
    };
    return api.render_context_render(context, params);
}
#endif
