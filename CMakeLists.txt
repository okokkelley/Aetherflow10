cmake_minimum_required(VERSION 3.24)
project(rbx_ios_exec LANGUAGES C CXX OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OSX_SYSROOT iphoneos)
set(CMAKE_OSX_ARCHITECTURES arm64)
set(CMAKE_OSX_DEPLOYMENT_TARGET "15.0")

set(LUAU_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/third_party/luau" CACHE PATH "Path to Luau source")
set(LUAU_LIB_DIR "${LUAU_ROOT}/build-ios/Release-iphoneos" CACHE PATH "Path to built Luau iOS static libs")

add_library(rbx_ios_exec SHARED
    src/macho_utils.cpp
    src/scheduler_hook.cpp
    src/execution_engine.cpp
    src/scriptblox_client.mm
    src/overlay_ui.mm
    src/dylib_entry.mm
)

target_include_directories(rbx_ios_exec PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${LUAU_ROOT}/Compiler/include
    ${LUAU_ROOT}/Ast/include
    ${LUAU_ROOT}/VM/include
    ${LUAU_ROOT}/Common/include
)

target_link_directories(rbx_ios_exec PRIVATE ${LUAU_LIB_DIR})

target_link_libraries(rbx_ios_exec PRIVATE
    Luau.Compiler
    Luau.Ast
    Luau.VM
    "-framework Foundation"
    "-framework UIKit"
    "-framework QuartzCore"
    "-framework Metal"
)

target_compile_options(rbx_ios_exec PRIVATE -fobjc-arc -fvisibility=hidden -O2)

set_target_properties(rbx_ios_exec PROPERTIES
    BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist"
    OUTPUT_NAME "rbx_ios_exec"
)
