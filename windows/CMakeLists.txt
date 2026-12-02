# Project-level configuration.
cmake_minimum_required(VERSION 3.18)
project(Glaze LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "Glaze")
option(GLAZE_DEFAULT_SOFTWARE_WEBVIEW
  "Start this Windows build with software WebView2 enabled" OFF)

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# MSVC 14.51+ turns <experimental/coroutine> usage into a hard error. Some
# Windows plugins still include it transitively; suppress until they migrate.
add_definitions(-D_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)

# flutter_inappwebview_windows 0.6.x uses DEPENDS with add_custom_command(TARGET),
# which CMake 3.31+ rejects under CMP0175. Keep the old policy for plugin
# subdirectories until upstream fixes it.
set(CMAKE_POLICY_DEFAULT_CMP0175 OLD)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
# The shared D3D11 texture can hang the application when the chat view is
# created on affected AMD drivers. Use the plugin's CPU pixel-buffer bridge
# to hand WebView2 frames to Flutter without opening a shared GPU resource.
option(FLUTTER_WEBVIEW_WINDOWS_USE_TEXTURE_FALLBACK
  "Use PixelBuffer textures for Windows WebView2" ON)
include(flutter/generated_plugins.cmake)

if(FLUTTER_WEBVIEW_WINDOWS_USE_TEXTURE_FALLBACK AND
   TARGET flutter_inappwebview_windows_plugin)
  include(webview_capture.cmake)
  glaze_patch_webview_capture(flutter_inappwebview_windows_plugin webview_source_dir)

  # The fallback and software capture belong together. A WARP device
  # cannot share the normal GPU texture with Flutter's D3D11 device.
  set_property(SOURCE "${webview_source_dir}/custom_platform_view/graphics_context.cc"
    TARGET_DIRECTORY flutter_inappwebview_windows_plugin APPEND PROPERTY
    COMPILE_OPTIONS "/FI${CMAKE_CURRENT_SOURCE_DIR}/webview_capture_device.h")

  # The fallback's swizzler has a portable path. The plugin's global AVX2
  # compiler option would exclude older x64 CPUs.
  get_target_property(webview_compile_options
    flutter_inappwebview_windows_plugin COMPILE_OPTIONS)
  list(REMOVE_ITEM webview_compile_options "/arch:AVX2")
  set_property(TARGET flutter_inappwebview_windows_plugin
    PROPERTY COMPILE_OPTIONS ${webview_compile_options})
endif()


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT OR
    CMAKE_INSTALL_PREFIX STREQUAL "$<TARGET_FILE_DIR:${BINARY_NAME}>")
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# The Visual C++ runtime (msvcp140.dll and the rest) next to Glaze.exe. Windows
# loads a DLL from the program's folder before System32, so Glaze runs on the
# runtime it was built with instead of whatever the machine has: code built by
# MSVC 14.40+ crashes against an older msvcp140.dll (std::mutex changed), and
# many Windows 10 machines still carry 14.2x/14.3x. See docs/BUILD_NOTES.md.
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
include(InstallRequiredSystemLibraries)
if(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS)
  install(FILES ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    CONFIGURATIONS Profile;Release
    COMPONENT Runtime)
else()
  message(WARNING "Visual C++ runtime DLLs not found: the build will use "
    "whatever runtime the machine has, which may be too old.")
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
