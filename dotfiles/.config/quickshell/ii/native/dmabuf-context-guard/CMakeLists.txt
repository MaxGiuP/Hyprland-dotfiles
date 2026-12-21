cmake_minimum_required(VERSION 3.21)

project(linmax-dmabuf-context-guard LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Qt6 REQUIRED COMPONENTS Core Gui)
find_package(PkgConfig REQUIRED)
pkg_check_modules(EGL REQUIRED IMPORTED_TARGET egl)

add_library(qsdmabufguard SHARED
    dmabuf_context_guard.cpp
)

set_target_properties(qsdmabufguard PROPERTIES
    OUTPUT_NAME "qsdmabufguard"
    LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/dmabuf_context_guard.map"
)

target_link_options(qsdmabufguard PRIVATE
    "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/dmabuf_context_guard.map"
)

target_link_libraries(qsdmabufguard PRIVATE
    Qt6::Core
    Qt6::Gui
    PkgConfig::EGL
    ${CMAKE_DL_LIBS}
)

install(TARGETS qsdmabufguard
    LIBRARY DESTINATION "lib/quickshell"
)
