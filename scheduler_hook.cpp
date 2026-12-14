#include "scheduler_hook.hpp"
#include "offsets.hpp"
#include <atomic>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <chrono>

namespace rbx::scheduler {

namespace {

using GetSchedulerFn = uintptr_t(*)();
using JobStepFn = int(*)(uintptr_t job, uintptr_t stats);

FrameTickCallback g_tick_callback = nullptr;
uintptr_t* g_target_job_obj = nullptr;
uintptr_t* g_orig_vtable = nullptr;
std::unique_ptr<uintptr_t[]> g_shadow_vtable;
JobStepFn g_orig_job_step = nullptr;
uintptr_t g_script_context = 0;
std::atomic<bool> g_hook_installed{false};

std::string read_libcxx_string(uintptr_t addr) {
    if (!addr) return {};
    const auto* raw = reinterpret_cast<const uint8_t*>(addr);
    if ((raw[0] & 1) == 0) {
        size_t len = raw[0] >> 1;
        if (len > 22) return {};
        return std::string(reinterpret_cast<const char*>(raw + 1), len);
    } else {
        size_t len = *reinterpret_cast<const size_t*>(raw + 8);
        const char* ptr = *reinterpret_cast<const char* const*>(raw + 16);
        if (!ptr || len > 256) return {};
        return std::string(ptr, len);
    }
}

int hooked_job_step(uintptr_t job, uintptr_t stats) {
    if (g_tick_callback && g_script_context) {
        g_tick_callback(g_script_context);
    }
    return g_orig_job_step ? g_orig_job_step(job, stats) : 0;
}

} // namespace

bool install_scheduler_hook(uintptr_t image_base, intptr_t /*aslr_slide*/, FrameTickCallback on_tick) {
    if (g_hook_installed.load()) return true;
    if (rbx::offsets::kOffsets.task_scheduler_singleton == 0) return false;

    g_tick_callback = std::move(on_tick);
    const uintptr_t sched_fn_addr = (rbx::offsets::kOffsets.task_scheduler_singleton - 0x100000000ULL) + image_base;
    auto get_scheduler = reinterpret_cast<GetSchedulerFn>(sched_fn_addr);

    for (int attempt = 0; attempt < 300; ++attempt) {
        uintptr_t scheduler = get_scheduler();
        if (scheduler) {
            uintptr_t jobs_begin = *reinterpret_cast<uintptr_t*>(scheduler + rbx::offsets::kDisp.scheduler_jobs_begin);
            uintptr_t jobs_end   = *reinterpret_cast<uintptr_t*>(scheduler + rbx::offsets::kDisp.scheduler_jobs_end);

            for (uintptr_t cur = jobs_begin; cur + 16 <= jobs_end; cur += 16) {
                uintptr_t job = *reinterpret_cast<uintptr_t*>(cur);
                if (!job) continue;

                std::string name = read_libcxx_string(job + rbx::offsets::kDisp.job_name_offset);
                if (name == "WaitingHybridScriptsJob") {
                    uintptr_t sc = *reinterpret_cast<uintptr_t*>(job + rbx::offsets::kDisp.waiting_hybrid_sc_off);
                    if (!sc) continue;

                    uintptr_t* orig_vt = *reinterpret_cast<uintptr_t**>(job);
                    const size_t slots = rbx::offsets::kDisp.job_vtable_slot_count;
                    const size_t step_idx = rbx::offsets::kDisp.job_vtable_step_index;
                    if (step_idx >= slots) return false;

                    auto shadow = std::make_unique<uintptr_t[]>(slots);
                    std::memcpy(shadow.get(), orig_vt, slots * sizeof(uintptr_t));

                    g_orig_job_step = reinterpret_cast<JobStepFn>(shadow[step_idx]);
                    shadow[step_idx] = reinterpret_cast<uintptr_t>(&hooked_job_step);

                    g_target_job_obj = reinterpret_cast<uintptr_t*>(job);
                    g_orig_vtable = orig_vt;
                    g_shadow_vtable = std::move(shadow);
                    g_script_context = sc;

                    *g_target_job_obj = reinterpret_cast<uintptr_t>(g_shadow_vtable.get());
                    g_hook_installed.store(true);
                    return true;
                }
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
    return false;
}

void remove_scheduler_hook() {
    if (!g_hook_installed.load()) return;
    if (g_target_job_obj && g_orig_vtable) {
        *g_target_job_obj = reinterpret_cast<uintptr_t>(g_orig_vtable);
    }
    g_shadow_vtable.reset();
    g_target_job_obj = nullptr;
    g_orig_vtable = nullptr;
    g_orig_job_step = nullptr;
    g_script_context = 0;
    g_hook_installed.store(false);
}

} // namespace rbx::scheduler
