#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <GameInput.h>
#include <mmdeviceapi.h>
#include "gdextension_interface.h"
#include <stdint.h>

// Only the SDK glue lives here. The system GameInput runtime timestamps
// readings asynchronously. Never register a hook or request background input.
static HMODULE runtime;
static IGameInput *input;
static DWORD owner;
extern "C" uint64_t input_now() {
    if (owner != GetCurrentThreadId()) return 0;
    if (!runtime) {
        runtime = LoadLibraryExW(L"GameInput.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!runtime) return 0;
        auto create = reinterpret_cast<decltype(&GameInputCreate)>(GetProcAddress(runtime, "GameInputCreate"));
        if (create && SUCCEEDED(create(&input))) input->SetFocusPolicy(GameInputDisableBackgroundInput);
    }
    return input ? input->GetCurrentTimestamp() : 0;
}

// Return only the state of the requested gameplay key. Reading handles
// remain on the calling thread and are released before returning to Godot.
extern "C" int read_history(int vk, uint64_t since, uint64_t *times, uint8_t *states, int capacity) {
    if (!input || owner != GetCurrentThreadId()) return 0;
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    if (pid != GetCurrentProcessId()) return 0;
    IGameInputReading *r = nullptr;
    if (FAILED(input->GetCurrentReading(GameInputKindKeyboard, nullptr, &r))) return 0;
    int n = 0;
    while (r && n < capacity) {
        GameInputKeyState keys[256];
        uint32_t count = r->GetKeyState(256, keys);
        bool down = false;
        for (uint32_t i = 0; i < count; ++i) {
            int key = keys[i].virtualKey;
            down |= key == vk || (vk == VK_MENU && (key == VK_LMENU || key == VK_RMENU))
                || (vk == VK_SHIFT && (key == VK_LSHIFT || key == VK_RSHIFT));
        }
        times[n] = r->GetTimestamp();
        states[n++] = down;
        IGameInputReading *prev = nullptr;
        if (times[n-1] > since && n < capacity)
            input->GetPreviousReading(r, GameInputKindKeyboard, nullptr, &prev);
        r->Release();
        r = prev;
    }
    return n;
}

// Opaque local profile key. No device names are sent or persisted.
extern "C" int64_t endpoint_id() {
    if (owner != GetCurrentThreadId()) return 0;
    HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    IMMDeviceEnumerator *e = nullptr;
    IMMDevice *device = nullptr;
    LPWSTR id = nullptr;
    uint64_t hash = 0;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&e)))
        && SUCCEEDED(e->GetDefaultAudioEndpoint(eRender, eConsole, &device))
        && SUCCEEDED(device->GetId(&id))) {
        for (auto p = id; *p; ++p) hash = hash * 131 + *p;
    }
    CoTaskMemFree(id);
    if (device) device->Release();
    if (e) e->Release();
    if (SUCCEEDED(init)) CoUninitialize();
    return int64_t(hash & INT64_MAX);
}

extern "C" int64_t timing_query(int64_t);
static GDExtensionInterfaceGetProcAddress api;
static GDExtensionClassLibraryPtr library;
#define API(type, name) reinterpret_cast<GDExtensionInterface##type>(api(name))
static GDExtensionVariantFromTypeConstructorFunc to_variant;
static GDExtensionTypeFromVariantConstructorFunc from_variant;
static GDExtensionInterfaceVariantGetType variant_type;

static void call(void *, void *, const void *const *args, int64_t count, void *out, GDExtensionCallError *error) {
    if (count != 1 || variant_type(args[0]) != GDEXTENSION_VARIANT_TYPE_INT) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->argument = 0;
        error->expected = GDEXTENSION_VARIANT_TYPE_INT;
        return;
    }
    int64_t arg;
    from_variant(&arg, const_cast<void *>(args[0]));
    int64_t result = timing_query(arg);
    to_variant(out, &result);
    error->error = GDEXTENSION_CALL_OK;
}
static void ptrcall(void *, void *, const void *const *args, void *out) {
    *static_cast<int64_t *>(out) = timing_query(*static_cast<const int64_t *>(args[0]));
}
struct Name {
    void *value;
    Name(const char *s) { API(StringNameNewWithLatin1Chars,"string_name_new_with_latin1_chars")(&value,s,false); }
    ~Name() { API(VariantGetPtrDestructor,"variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&value); }
};
static void init(void *, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    owner = GetCurrentThreadId();
    Name name("ReCordTiming"), parent("Object"), method("query"), empty(""), code("code");
    GDExtensionClassCreationInfo6 cls{};
    cls.is_abstract = cls.is_exposed = true;
    cls.free_instance_func = [](void *, void *){};
    API(ClassdbRegisterExtensionClass6,"classdb_register_extension_class6")(library,&name,&parent,&cls);
    auto type = GDEXTENSION_VARIANT_TYPE_INT;
    to_variant = API(GetVariantFromTypeConstructor,"get_variant_from_type_constructor")(type);
    from_variant = API(GetVariantToTypeConstructor,"get_variant_to_type_constructor")(type);
    variant_type = API(VariantGetType,"variant_get_type");
    void *text = nullptr;
    API(StringNewWithLatin1Chars,"string_new_with_latin1_chars")(&text,"");
    GDExtensionPropertyInfo result{type,&empty,&empty,0,&text,6};
    GDExtensionPropertyInfo arg{type,&code,&empty,0,&text,6};
    GDExtensionClassMethodArgumentMetadata meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
    GDExtensionClassMethodInfo info{};
    info.name = &method;
    info.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_STATIC;
    info.call_func = call;
    info.ptrcall_func = ptrcall;
    info.has_return_value = true;
    info.return_value_info = &result;
    info.return_value_metadata = meta;
    info.argument_count = 1;
    info.arguments_info = &arg;
    info.arguments_metadata = &meta;
    API(ClassdbRegisterExtensionClassMethod,"classdb_register_extension_class_method")(library,&name,&info);
    API(VariantGetPtrDestructor,"variant_get_ptr_destructor")(GDEXTENSION_VARIANT_TYPE_STRING)(&text);
}
static void finish(void *, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    Name name("ReCordTiming");
    API(ClassdbUnregisterExtensionClass,"classdb_unregister_extension_class")(library,&name);
    if (input) input->Release();
    if (runtime) FreeLibrary(runtime);
    input = nullptr;
    runtime = nullptr;
    owner = 0;
}
extern "C" uint8_t setup(GDExtensionInterfaceGetProcAddress get, void *lib, GDExtensionInitialization *info) {
    api = get;
    library = lib;
    *info = {GDEXTENSION_INITIALIZATION_SCENE,nullptr,init,finish};
    return true;
}
