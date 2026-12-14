#import <Foundation/Foundation.h>
#include <thread>
#include <chrono>
#include "macho_utils.hpp"
#include "scheduler_hook.hpp"
#include "execution_engine.hpp"
#import "overlay_ui.h"

namespace {

void bootstrap_worker() {
    std::this_thread::sleep_for(std::chrono::seconds(2));
    auto img = rbx::macho::find_main_image();
    if (!img) return;
    rbx::exec::init(img->base_addr, img->aslr_slide);
    [[RbxExecutorOverlay sharedInstance] installOverlay];
    rbx::scheduler::install_scheduler_hook(
        img->base_addr,
        img->aslr_slide,
        [](uintptr_t script_context) {
            rbx::exec::drain_queue(script_context);
        }
    );
}

__attribute__((constructor))
static void rbx_ios_exec_ctor() {
    std::thread(bootstrap_worker).detach();
}

__attribute__((destructor))
static void rbx_ios_exec_dtor() {
    rbx::scheduler::remove_scheduler_hook();
}

} // namespace
