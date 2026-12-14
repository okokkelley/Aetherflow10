#include "execution_engine.hpp"
#include "offsets.hpp"
#include "luacode.h"
#include <mutex>
#include <deque>
#include <vector>
#include <cstring>
#include <exception>

namespace rbx::exec {

namespace {

constexpr int LUA_GLOBALSINDEX = -10002;

class RobloxBytecodeEncoder final : public Luau::BytecodeEncoder {
public:
    void encode(uint32_t* data, size_t count) override {
        for (size_t i = 0; i < count; ++i) {
            uint8_t op = static_cast<uint8_t>(data[i] & 0xFF);
            uint8_t encoded_op = static_cast<uint8_t>((op * 227U) & 0xFFU);
            data[i] = (data[i] & ~0xFFU) | encoded_op;
        }
    }
};

using lua_CFunction    = int(*)(uintptr_t lua_state);
using lua_Continuation = int(*)(uintptr_t lua_state, int status);

using GetGlobalStateFn = uintptr_t(*)(uintptr_t script_context, int state_type, uint64_t* identity_tag);
using RbxLuauLoadFn    = int(*)(uintptr_t lua_state, const char* chunkname, const char* data, size_t size, int env);
using RbxTaskDeferFn   = int(*)(uintptr_t lua_state);
using RbxNewThreadFn   = uintptr_t(*)(uintptr_t lua_state);
using RbxSetTopFn      = void(*)(uintptr_t lua_state, int idx);
using RbxPushCClosureFn= void(*)(uintptr_t lua_state, lua_CFunction fn, const char* debugname, int nup, lua_Continuation cont);
using RbxSetFieldFn    = void(*)(uintptr_t lua_state, int idx, const char* k);
using RbxPrintFn       = void(*)(int level, const char* fmt, ...);

GetGlobalStateFn  fn_get_global_state = nullptr;
RbxLuauLoadFn     fn_luau_load        = nullptr;
RbxTaskDeferFn    fn_task_defer       = nullptr;
RbxNewThreadFn    fn_new_thread       = nullptr;
RbxSetTopFn       fn_settop           = nullptr;
RbxPushCClosureFn fn_pushcclosurek    = nullptr;
RbxSetFieldFn     fn_setfield         = nullptr;
RbxPrintFn        fn_print            = nullptr;

std::mutex g_queue_mtx;
std::deque<std::string> g_script_queue;

uintptr_t rebase_va(uintptr_t base, uintptr_t unslid) {
    return unslid ? ((unslid - 0x100000000ULL) + base) : 0;
}

int cfn_identifyexecutor(uintptr_t L) {
    if (fn_print) fn_print(0, "AetherFlow iOS 1.3.1 (ScriptBlox Sync)");
    return 0;
}

void register_custom_globals(uintptr_t L) {
    if (!fn_pushcclosurek || !fn_setfield) return;
    fn_pushcclosurek(L, &cfn_identifyexecutor, "identifyexecutor", 0, nullptr);
    fn_setfield(L, LUA_GLOBALSINDEX, "identifyexecutor");
}

} // namespace

void init(uintptr_t image_base, intptr_t /*aslr_slide*/) {
    using namespace rbx::offsets;
    fn_get_global_state = reinterpret_cast<GetGlobalStateFn>(rebase_va(image_base, kOffsets.script_context_get_state));
    fn_luau_load        = reinterpret_cast<RbxLuauLoadFn>(rebase_va(image_base, kOffsets.rbx_luau_load));
    fn_task_defer       = reinterpret_cast<RbxTaskDeferFn>(rebase_va(image_base, kOffsets.rbx_task_defer));
    fn_new_thread       = reinterpret_cast<RbxNewThreadFn>(rebase_va(image_base, kOffsets.rbx_newthread));
    fn_settop           = reinterpret_cast<RbxSetTopFn>(rebase_va(image_base, kOffsets.rbx_settop));
    fn_pushcclosurek    = reinterpret_cast<RbxPushCClosureFn>(rebase_va(image_base, kOffsets.rbx_pushcclosurek));
    fn_setfield         = reinterpret_cast<RbxSetFieldFn>(rebase_va(image_base, kOffsets.rbx_setfield));
    fn_print            = reinterpret_cast<RbxPrintFn>(rebase_va(image_base, kOffsets.rbx_print));
}

void enqueue_script(std::string source) {
    std::lock_guard<std::mutex> lock(g_queue_mtx);
    g_script_queue.push_back(std::move(source));
}

void elevate_thread_capabilities(uintptr_t lua_state, uint32_t identity, uint64_t capabilities) {
    if (!lua_state) return;
    uintptr_t extra_space = *reinterpret_cast<uintptr_t*>(lua_state + rbx::offsets::kDisp.lua_state_userdata);
    if (!extra_space) return;

    *reinterpret_cast<uint32_t*>(extra_space + rbx::offsets::kDisp.extraspace_identity) = identity;
    *reinterpret_cast<uint64_t*>(extra_space + rbx::offsets::kDisp.extraspace_capabilities) = capabilities;
}

ExecResult execute_immediate(uintptr_t script_context, std::string_view source) {
    if (!script_context || !fn_get_global_state || !fn_luau_load || !fn_task_defer || !fn_new_thread) {
        return {false, "Engine function pointers unresolved (run scripts/dump_offsets.py)"};
    }

    uint64_t state_tag = 0;
    uintptr_t global_state = fn_get_global_state(script_context, 0, &state_tag);
    if (!global_state) return {false, "ScriptContext::getGlobalState returned null"};

    uintptr_t exec_thread = fn_new_thread(global_state);
    if (!exec_thread) return {false, "lua_newthread returned null"};

    if (fn_settop) fn_settop(global_state, -2);

    elevate_thread_capabilities(exec_thread, 8, 0xFFFFFFFFFFFFFFFFULL);
    register_custom_globals(exec_thread);

    std::string bytecode;
    try {
        Luau::CompileOptions opts{};
        opts.optimizationLevel = 1;
        opts.debugLevel = 1;
        RobloxBytecodeEncoder encoder;
        bytecode = Luau::compile(std::string(source), opts, {}, &encoder);
    } catch (const std::exception& ex) {
        if (fn_print) fn_print(3, "[AetherFlow] Compiler exception: %s", ex.what());
        return {false, ex.what()};
    } catch (...) {
        if (fn_print) fn_print(3, "[AetherFlow] Unknown compiler exception");
        return {false, "Unknown compiler exception"};
    }

    if (bytecode.empty() || bytecode[0] == 0) {
        std::string compile_err = bytecode.size() > 1 ? bytecode.substr(1) : "Luau compilation failed";
        if (fn_print) fn_print(3, "[AetherFlow] Compile error: %s", compile_err.c_str());
        return {false, compile_err};
    }

    int load_status = fn_luau_load(exec_thread, "@AetherFlow", bytecode.data(), bytecode.size(), 0);
    if (load_status != 0) {
        if (fn_print) fn_print(3, "[AetherFlow] luau_load failed with status %d", load_status);
        return {false, "luau_load rejected bytecode"};
    }

    fn_task_defer(exec_thread);
    return {true, {}};
}

void drain_queue(uintptr_t script_context) {
    std::deque<std::string> pending;
    {
        std::lock_guard<std::mutex> lock(g_queue_mtx);
        if (g_script_queue.empty()) return;
        pending.swap(g_script_queue);
    }
    for (const auto& script : pending) {
        execute_immediate(script_context, script);
    }
}

} // namespace rbx::exec
