#pragma once
#include <cstdint>
#include <cstddef>

namespace rbx::offsets {

struct BuildOffsets {
    uintptr_t task_scheduler_singleton = 0x0;
    uintptr_t script_context_get_state = 0x0;
    uintptr_t rbx_luau_load            = 0x0;
    uintptr_t rbx_task_defer           = 0x0;
    uintptr_t rbx_newthread            = 0x0;
    uintptr_t rbx_settop               = 0x0;
    uintptr_t rbx_pushcclosurek        = 0x0;
    uintptr_t rbx_setfield             = 0x0;
    uintptr_t rbx_print                = 0x0;
};

struct StructDisplacements {
    size_t scheduler_jobs_begin    = 0x188;
    size_t scheduler_jobs_end      = 0x190;
    size_t job_vtable_step_index   = 0x6;
    size_t job_vtable_slot_count   = 0x20;
    size_t job_name_offset         = 0x10;
    size_t waiting_hybrid_sc_off   = 0x1A8;
    size_t lua_state_userdata      = 0x48;
    size_t extraspace_identity     = 0x30;
    size_t extraspace_capabilities = 0x48;
};

inline constexpr BuildOffsets kOffsets{};
inline constexpr StructDisplacements kDisp{};

} // namespace rbx::offsets
