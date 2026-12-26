cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Keep the tray process independent of flutter_windows.dll and all plugins.
add_executable(${BINARY_NAME} WIN32
  "tray_host.cpp"
  "reminder_schedule.cpp"
  "Runner.rc"
  "runner.exe.manifest"
)
add_executable(${UI_BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "reminder_window.cpp"
  "speech.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

foreach(target ${BINARY_NAME} ${UI_BINARY_NAME})
  apply_standard_settings(${target})
  target_compile_options(${target} PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:/utf-8>")
  target_compile_definitions(${target} PRIVATE
    NOMINMAX
    "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
    "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
    "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
    "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
    "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
  )
  target_link_libraries(${target} PRIVATE "shell32.lib")
endforeach()

target_compile_definitions(${UI_BINARY_NAME} PRIVATE SHIKE_UI)
target_link_libraries(${UI_BINARY_NAME} PRIVATE flutter flutter_wrapper_app "dwmapi.lib" "winmm.lib")
target_include_directories(${UI_BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
add_dependencies(${UI_BINARY_NAME} flutter_assemble)
add_dependencies(${BINARY_NAME} ${UI_BINARY_NAME})
