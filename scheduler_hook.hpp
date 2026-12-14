#pragma once
#include <cstdint>
#include <functional>

namespace rbx::scheduler {

using FrameTickCallback = std::function<void(uintptr_t script_context)>;

bool install_scheduler_hook(uintptr_t image_base, intptr_t aslr_slide, FrameTickCallback on_tick);
void remove_scheduler_hook();

} // namespace rbx::scheduler
