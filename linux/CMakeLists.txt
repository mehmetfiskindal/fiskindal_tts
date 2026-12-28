cmake_minimum_required(VERSION 3.10)
set(PROJECT_NAME "fiskindal_tts")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "fiskindal_tts_plugin")

add_library(${PLUGIN_NAME} SHARED
  "flutter_tts_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::GTK)

find_package(PkgConfig REQUIRED)
pkg_check_modules(SPEECHD speech-dispatcher)
if(SPEECHD_FOUND)
  target_compile_definitions(${PLUGIN_NAME} PRIVATE FISKINDAL_HAS_SPEECHD=1)
  target_include_directories(${PLUGIN_NAME} PRIVATE ${SPEECHD_INCLUDE_DIRS})
  target_link_libraries(${PLUGIN_NAME} PRIVATE ${SPEECHD_LIBRARIES})
else()
  message(WARNING "speech-dispatcher (libspeechd-dev) not found; fiskindal_tts Linux plugin will build in stub mode.")
  target_compile_definitions(${PLUGIN_NAME} PRIVATE FISKINDAL_HAS_SPEECHD=0)
endif()

set(fiskindal_tts_bundled_libraries
  ""
  PARENT_SCOPE
)
