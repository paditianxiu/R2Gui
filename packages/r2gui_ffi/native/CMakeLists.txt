cmake_minimum_required(VERSION 3.25)
project(r2gui_native LANGUAGES C)

include(cmake/Radare2Release.cmake)
include(CTest)
set(R2GUI_SOURCE_ARCHIVE "" CACHE FILEPATH "Offline copy of the pinned official radare2 release")
set(R2GUI_GHIDRA_ARCHIVE "" CACHE FILEPATH "Offline copy of the pinned official r2ghidra release")
set(R2GUI_DOWNLOAD_DIR "${CMAKE_BINARY_DIR}/downloads" CACHE PATH "Shared cache for the radare2 tarball")
set(R2GUI_JOBS "4" CACHE STRING "Meson compilation job limit (empty uses Ninja's default)")
# Recover if a previously discovered executable disappeared. Also find a
# user installation when an IDE started from the desktop has a shorter PATH.
if(R2GUI_MESON AND NOT EXISTS "${R2GUI_MESON}")
  unset(R2GUI_MESON CACHE)
endif()
find_program(R2GUI_MESON NAMES meson PATHS "$ENV{HOME}/.local/bin" NO_CACHE)
if(NOT R2GUI_MESON)
  message(FATAL_ERROR
    "Meson is required to build radare2. On Arch Linux or CachyOS, install it "
    "with 'sudo pacman -S --needed meson', or make the Meson executable "
    "available to the IDE via PATH or ~/.local/bin.")
endif()

set(work_dir "${CMAKE_CURRENT_BINARY_DIR}/upstream")
set(meson_build "${CMAKE_CURRENT_BINARY_DIR}/meson-${R2GUI_RADARE2_VERSION}")
set(library "${meson_build}/libr2gui.so")
set(cross_file "")
if(ANDROID)
  if(NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux" OR
      NOT CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64)$")
    message(FATAL_ERROR "The Android build expects the Linux x86-64 NDK host tools.")
  endif()
  if(ANDROID_ABI STREQUAL "arm64-v8a")
    set(R2GUI_ANDROID_CPU aarch64)
    set(R2GUI_NDK_TRIPLE aarch64-linux-android)
  elseif(ANDROID_ABI STREQUAL "x86_64")
    set(R2GUI_ANDROID_CPU x86_64)
    set(R2GUI_NDK_TRIPLE x86_64-linux-android)
  else()
    message(FATAL_ERROR "Unsupported ANDROID_ABI: ${ANDROID_ABI}. Use arm64-v8a or x86_64.")
  endif()
  # The NDK's legacy CMake toolchain reports CMAKE_SYSTEM_VERSION=1 and
  # exposes the effective API via ANDROID_PLATFORM_LEVEL instead.
  if(DEFINED ANDROID_PLATFORM_LEVEL)
    set(R2GUI_ANDROID_API "${ANDROID_PLATFORM_LEVEL}")
  else()
    set(R2GUI_ANDROID_API "${CMAKE_SYSTEM_VERSION}")
  endif()
  set(R2GUI_NDK_BIN "${CMAKE_ANDROID_NDK}/toolchains/llvm/prebuilt/linux-x86_64/bin")
  if(NOT EXISTS "${R2GUI_NDK_BIN}/${R2GUI_NDK_TRIPLE}${R2GUI_ANDROID_API}-clang")
    message(FATAL_ERROR "NDK compiler wrapper missing for ${ANDROID_ABI} API ${R2GUI_ANDROID_API} in ${R2GUI_NDK_BIN}")
  endif()
  set(cross_file "${CMAKE_CURRENT_BINARY_DIR}/android.cross.ini")
  configure_file(cmake/Android.cross.ini.in "${cross_file}" @ONLY)
elseif(NOT CMAKE_SYSTEM_NAME STREQUAL "Linux" OR CMAKE_CROSSCOMPILING OR
       NOT CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64|aarch64|arm64)$")
  message(FATAL_ERROR "Use a native x86-64 or AArch64 Linux build, or the Android NDK toolchain.")
endif()

set(job_args)
if(R2GUI_JOBS)
  if(NOT R2GUI_JOBS MATCHES "^[1-9][0-9]*$")
    message(FATAL_ERROR "R2GUI_JOBS must be a positive integer.")
  endif()
  set(job_args --jobs "${R2GUI_JOBS}")
endif()

# Re-run setup when cached arguments change, including removal of an override.
set(config_inputs "${CMAKE_CURRENT_BINARY_DIR}/configure-inputs.txt")
file(GENERATE OUTPUT "${config_inputs}"
  CONTENT "${R2GUI_SOURCE_ARCHIVE}\n${R2GUI_GHIDRA_ARCHIVE}\n${R2GUI_DOWNLOAD_DIR}\n${R2GUI_MESON}\n")
set(config_stamp "${work_dir}/configured-${R2GUI_RADARE2_VERSION}.stamp")
add_custom_command(OUTPUT "${config_stamp}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${work_dir}"
  COMMAND "${CMAKE_COMMAND}" "-DARCHIVE=${R2GUI_SOURCE_ARCHIVE}"
    "-DGHIDRA_ARCHIVE=${R2GUI_GHIDRA_ARCHIVE}" "-DDOWNLOAD_DIR=${R2GUI_DOWNLOAD_DIR}" "-DWORK_DIR=${work_dir}"
    "-DNATIVE_SOURCE_DIR=${CMAKE_CURRENT_SOURCE_DIR}" -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/PrepareRadare2.cmake"
  COMMAND "${CMAKE_COMMAND}" "-DMESON=${R2GUI_MESON}"
    "-DSOURCE_DIR=${work_dir}/${R2GUI_RADARE2_NAME}" "-DBUILD_DIR=${meson_build}"
    "-DCROSS_FILE=${cross_file}" -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/ConfigureRadare2.cmake"
  COMMAND "${CMAKE_COMMAND}" -E touch "${config_stamp}"
  DEPENDS CMakeLists.txt cmake/Radare2Release.cmake cmake/PrepareRadare2.cmake
    cmake/ConfigureRadare2.cmake cmake/R2GhidraRelease.cmake cmake/R2Ghidra.meson.build
    r2gui.c r2gui.h r2gui.map bundle_sleigh.py
    "${config_inputs}" ${cross_file} ${R2GUI_SOURCE_ARCHIVE} ${R2GUI_GHIDRA_ARCHIVE}
  VERBATIM USES_TERMINAL)

# Delegate incremental compilation to Meson's Ninja graph. Stage one ordinary
# ELF file at a stable path for the Flutter hook and standalone CMake installs.
add_custom_target(r2gui ALL
  COMMAND "${R2GUI_MESON}" compile -C "${meson_build}" ${job_args} r2gui
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${library}" "${CMAKE_CURRENT_BINARY_DIR}/libr2gui.so"
  BYPRODUCTS "${CMAKE_CURRENT_BINARY_DIR}/libr2gui.so"
  DEPENDS "${config_stamp}"
  VERBATIM USES_TERMINAL)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/libr2gui.so" DESTINATION lib)
install(FILES r2gui.h DESTINATION include)

if(BUILD_TESTING AND NOT ANDROID)
  add_executable(r2gui_smoke tests/smoke.c)
  target_include_directories(r2gui_smoke PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
  target_link_libraries(r2gui_smoke PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/libr2gui.so")
  set_target_properties(r2gui_smoke PROPERTIES BUILD_RPATH "${CMAKE_CURRENT_BINARY_DIR}")
  add_dependencies(r2gui_smoke r2gui)
  add_test(NAME r2gui_smoke COMMAND r2gui_smoke "${R2GUI_RADARE2_VERSION}")
endif()
