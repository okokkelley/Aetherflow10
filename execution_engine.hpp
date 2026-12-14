#pragma once
#include <string>
#include <string_view>
#include <cstdint>

namespace rbx::exec {

struct ExecResult {
    bool ok = false;
    std::string error;
};

void init(uintptr_t image_base, intptr_t aslr_slide);
void enqueue_script(std::string source);
void drain_queue(uintptr_t script_context);
void elevate_thread_capabilities(uintptr_t lua_state, uint32_t identity = 8, uint64_t capabilities = 0xFFFFFFFFFFFFFFFFULL);
ExecResult execute_immediate(uintptr_t script_context, std::string_view source);

} // namespace rbx::exec
