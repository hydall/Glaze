# Build the pinned plugin with the capture fix, without modifying Flutter's
# shared package cache. All sources use the same copy of the bridge header.
function(glaze_patch_webview_capture target output_source_dir)
  find_package(Git REQUIRED)
  get_target_property(original_dir ${target} SOURCE_DIR)
  get_target_property(original_sources ${target} SOURCES)
  set(patched_dir "${CMAKE_CURRENT_BINARY_DIR}/glaze_webview_source")
  set(patch "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/webview_capture_frames.patch")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${patch}"
    "${original_dir}/custom_platform_view/texture_bridge.h"
    "${original_dir}/custom_platform_view/texture_bridge.cc"
    "${original_dir}/custom_platform_view/texture_bridge_fallback.cc")

  file(COPY "${original_dir}/" DESTINATION "${patched_dir}")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E env
      "GIT_CEILING_DIRECTORIES=${CMAKE_CURRENT_BINARY_DIR}"
      "${GIT_EXECUTABLE}" apply --no-index "${patch}"
    WORKING_DIRECTORY "${patched_dir}"
    RESULT_VARIABLE patch_result
    ERROR_VARIABLE patch_error)
  if(NOT patch_result EQUAL 0)
    message(FATAL_ERROR "Could not apply the WebView2 capture fix: ${patch_error}")
  endif()

  foreach(source IN LISTS original_sources)
    list(APPEND patched_sources "${patched_dir}/${source}")
  endforeach()
  set_property(TARGET ${target} PROPERTY SOURCES "${patched_sources}")
  set(${output_source_dir} "${patched_dir}" PARENT_SCOPE)
endfunction()
