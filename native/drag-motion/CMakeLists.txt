cmake_minimum_required(VERSION 3.22)
project(pentad_drag_motion LANGUAGES CXX)
find_package(PkgConfig REQUIRED)
# Any installed Hyprland: PLUGIN_INIT refuses a compositor whose build hash differs from the headers.
pkg_check_modules(HYPR REQUIRED IMPORTED_TARGET hyprland>=0.57.2)
add_library(pentad-drag-motion MODULE plugin.cpp)
target_compile_features(pentad-drag-motion PRIVATE cxx_std_23)
# The renderer has no public accessor for the icon pass it just appended.
target_compile_options(pentad-drag-motion PRIVATE -fno-access-control)
target_link_libraries(pentad-drag-motion PRIVATE PkgConfig::HYPR)
