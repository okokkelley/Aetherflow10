#pragma once
#include <cstdint>
#include <cstddef>
#include <optional>
#include <string_view>

namespace rbx::macho {

struct ImageInfo {
    uintptr_t base_addr = 0;
    intptr_t  aslr_slide = 0;
    uintptr_t text_start = 0;
    size_t    text_size  = 0;
};

std::optional<ImageInfo> find_main_image();
uintptr_t rebase(const ImageInfo& img, uintptr_t unslid_va);
std::optional<uintptr_t> scan_pattern(const ImageInfo& img, std::string_view pattern);
std::optional<uintptr_t> decode_adrp_add(uintptr_t pc);

} // namespace rbx::macho
