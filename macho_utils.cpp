#include "macho_utils.hpp"
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/getsect.h>
#include <vector>
#include <charconv>

namespace rbx::macho {

namespace {
constexpr uintptr_t kDefaultMachO64Base = 0x100000000ULL;

struct PatternByte {
    uint8_t value;
    bool wildcard;
};

std::vector<PatternByte> parse_pattern(std::string_view pattern) {
    std::vector<PatternByte> out;
    size_t i = 0;
    while (i < pattern.size()) {
        while (i < pattern.size() && pattern[i] == ' ') ++i;
        if (i >= pattern.size()) break;
        size_t end = pattern.find(' ', i);
        if (end == std::string_view::npos) end = pattern.size();
        std::string_view token = pattern.substr(i, end - i);
        if (token == "?" || token == "??") {
            out.push_back({0, true});
        } else if (token.size() == 2) {
            uint8_t val = 0;
            auto [ptr, ec] = std::from_chars(token.data(), token.data() + 2, val, 16);
            if (ec == std::errc{}) out.push_back({val, false});
        }
        i = end;
    }
    return out;
}
} // namespace

std::optional<ImageInfo> find_main_image() {
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; ++i) {
        const mach_header* hdr = _dyld_get_image_header(i);
        if (!hdr || hdr->filetype != MH_EXECUTE) continue;
        ImageInfo info{};
        info.base_addr = reinterpret_cast<uintptr_t>(hdr);
        info.aslr_slide = _dyld_get_image_vmaddr_slide(i);
        unsigned long text_sz = 0;
        const uint8_t* text_ptr = getsectiondata(reinterpret_cast<const mach_header_64*>(hdr), "__TEXT", "__text", &text_sz);
        if (text_ptr && text_sz > 0) {
            info.text_start = reinterpret_cast<uintptr_t>(text_ptr);
            info.text_size = static_cast<size_t>(text_sz);
        }
        return info;
    }
    return std::nullopt;
}

uintptr_t rebase(const ImageInfo& img, uintptr_t unslid_va) {
    if (unslid_va == 0) return 0;
    return (unslid_va - kDefaultMachO64Base) + img.base_addr;
}

std::optional<uintptr_t> scan_pattern(const ImageInfo& img, std::string_view pattern) {
    if (img.text_start == 0 || img.text_size == 0) return std::nullopt;
    auto pat = parse_pattern(pattern);
    if (pat.empty() || pat.size() > img.text_size) return std::nullopt;
    const auto* mem = reinterpret_cast<const uint8_t*>(img.text_start);
    const size_t limit = img.text_size - pat.size();
    for (size_t offset = 0; offset <= limit; ++offset) {
        bool matched = true;
        for (size_t j = 0; j < pat.size(); ++j) {
            if (!pat[j].wildcard && mem[offset + j] != pat[j].value) {
                matched = false;
                break;
            }
        }
        if (matched) return img.text_start + offset;
    }
    return std::nullopt;
}

std::optional<uintptr_t> decode_adrp_add(uintptr_t pc) {
    const uint32_t inst0 = *reinterpret_cast<const uint32_t*>(pc);
    const uint32_t inst1 = *reinterpret_cast<const uint32_t*>(pc + 4);
    if ((inst0 & 0x9F000000U) != 0x90000000U) return std::nullopt;
    const int64_t immlo = (inst0 >> 29) & 0x3;
    const int64_t immhi = (inst0 >> 5) & 0x7FFFF;
    int64_t imm = (immhi << 2) | immlo;
    if (imm & (1LL << 20)) imm |= ~((1LL << 21) - 1);
    const uintptr_t page_base = (pc & ~0xFFFULL) + (imm << 12);
    if ((inst1 & 0xFFC00000U) == 0x91000000U) {
        const uint32_t shift = (inst1 >> 22) & 0x3;
        uint64_t imm12 = (inst1 >> 10) & 0xFFF;
        if (shift == 1) imm12 <<= 12;
        return page_base + imm12;
    }
    return std::nullopt;
}

} // namespace rbx::macho
