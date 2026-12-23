cmake_minimum_required(VERSION 3.25)
include("${CMAKE_CURRENT_LIST_DIR}/Radare2Release.cmake")

include("${CMAKE_CURRENT_LIST_DIR}/R2GhidraRelease.cmake")

# Share verified downloads among ABI builds while keeping source trees private.
function(release_archive name url expected override result)
  if(override)
    set(path "${override}")
  else()
    file(MAKE_DIRECTORY "${DOWNLOAD_DIR}")
    set(path "${DOWNLOAD_DIR}/${name}.tar.xz")
    file(LOCK "${path}.lock" GUARD FUNCTION TIMEOUT 300)
    if(NOT EXISTS "${path}")
      file(DOWNLOAD "${url}" "${path}.part" TLS_VERIFY ON TIMEOUT 240
        INACTIVITY_TIMEOUT 30 STATUS status)
      list(GET status 0 code)
      if(NOT code EQUAL 0)
        file(REMOVE "${path}.part")
        list(GET status 1 reason)
        message(FATAL_ERROR "Cannot download ${name}: ${reason}. Provide the official release archive for an offline build.")
      endif()
      file(SHA256 "${path}.part" digest)
      if(NOT digest STREQUAL expected)
        file(REMOVE "${path}.part")
        message(FATAL_ERROR "SHA-256 mismatch for ${url}: ${digest}")
      endif()
      file(RENAME "${path}.part" "${path}")
    endif()
  endif()
  file(SHA256 "${path}" digest)
  if(NOT digest STREQUAL expected)
    message(FATAL_ERROR "SHA-256 mismatch for ${path}: ${digest}")
  endif()
  set(${result} "${path}" PARENT_SCOPE)
endfunction()

release_archive("${R2GUI_RADARE2_NAME}" "${R2GUI_RADARE2_URL}"
  "${R2GUI_RADARE2_SHA256}" "${ARCHIVE}" archive)
release_archive("${R2GUI_GHIDRA_NAME}" "${R2GUI_GHIDRA_URL}"
  "${R2GUI_GHIDRA_SHA256}" "${GHIDRA_ARCHIVE}" ghidra_archive)

set(upstream "${WORK_DIR}/${R2GUI_RADARE2_NAME}")
set(pristine "${WORK_DIR}/meson-${R2GUI_RADARE2_VERSION}.build")
set(sdb_pristine "${WORK_DIR}/sdb-${R2GUI_RADARE2_VERSION}.build")
set(io_pristine "${WORK_DIR}/io-${R2GUI_RADARE2_VERSION}.build")
if(NOT EXISTS "${pristine}" OR NOT EXISTS "${sdb_pristine}" OR
    NOT EXISTS "${io_pristine}" OR
    NOT EXISTS "${upstream}/meson.build")
  file(REMOVE_RECURSE "${upstream}")
  file(ARCHIVE_EXTRACT INPUT "${archive}" DESTINATION "${WORK_DIR}")
  file(COPY_FILE "${upstream}/meson.build" "${pristine}")
  file(COPY_FILE "${upstream}/subprojects/sdb/meson.build" "${sdb_pristine}")
  file(COPY_FILE "${upstream}/libr/io/meson.build" "${io_pristine}")
endif()

# Adapt upstream's unified target and keep its static dependency graph.
# Pull registered plugins through their references. Extracting every object
# forces in inactive plugins and duplicates shared implementation symbols.
file(READ "${pristine}" meson)
set(original [=[  # own objects are forced in, bundled third party code is pulled from the archives on demand
  libr = shared_library('r',
    objects: libr_objs,]=])
set(replacement [=[  add_languages('cpp', native: false, required: true)
  subdir('r2gui')
  bridge_exports = files('r2gui/r2gui.map')
  libr = shared_library('r2gui', files('r2gui/r2gui.c'),
    r2gui_sleigh[0], r2gui_sleigh[1],
    link_with: r2gui_ghidra,
    include_directories: [platform_inc, include_directories('r2gui')],
    c_args: ['-fvisibility=hidden'],]=])
string(FIND "${meson}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The unified-library declaration changed. Review the version-pinned Meson integration.")
endif()
string(REPLACE "${original}" "${replacement}" meson "${meson}")
set(original [=[    link_args: libr_link_args,
    link_depends: libr_link_depends,
    install: true,
    install_rpath: rpath_lib,
    soversion: r2_libversion
  )]=])
set(replacement [=[    link_args: libr_link_args + r2gui_cpp_link_args + ['-Wl,--version-script=' + (meson.current_source_dir() / 'r2gui/r2gui.map')],
    link_depends: libr_link_depends + bridge_exports,
    install: true
  )]=])
string(FIND "${meson}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The unified-library link settings changed. Review the version-pinned Meson integration.")
endif()
string(REPLACE "${original}" "${replacement}" meson "${meson}")
# C sources for the embedded SDB databases must be generated on the build
# machine. The sdb 2.6.2 `sdb_native` target also needs a build-machine library.
set(original "sdb_exe = libsdb_sp.get_variable('sdb_exe')")
string(FIND "${meson}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The upstream SDB tool declaration changed.")
endif()
string(REPLACE "${original}" [=[sdb_exe = libsdb_sp.get_variable('sdb_native_exe')]=] meson "${meson}")
string(REPLACE "input : sdb_exe," "input : libsdb_sp.get_variable('sdb_exe')," meson "${meson}")
file(READ "${sdb_pristine}" sdb_meson)
set(original [=[  sdb_native_exe = executable('sdb_native', join_paths('src','entry.c'),
    include_directories: sdb_inc,
    link_with: [link_with],]=])
set(replacement [=[  sdb_native_lib = static_library('sdb_native_lib', libsdb_sources,
    include_directories: sdb_inc,
    native: true,
    install: false,
  )
  sdb_native_exe = executable('sdb_native', join_paths('src','entry.c'),
    include_directories: sdb_inc,
    link_with: sdb_native_lib,
    native: true,]=])
string(FIND "${sdb_meson}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The upstream sdb_native declaration changed.")
endif()
string(REPLACE "${original}" "${replacement}" sdb_meson "${sdb_meson}")
file(WRITE "${WORK_DIR}/r2gui-sdb-meson.build" "${sdb_meson}")
file(COPY_FILE "${WORK_DIR}/r2gui-sdb-meson.build"
  "${upstream}/subprojects/sdb/meson.build" ONLY_IF_DIFFERENT)

# The local-file build does not register GProbe. Upstream still compiles its
# serial-port driver unconditionally, which requires stropts.h in this setup.
file(READ "${io_pristine}" io_meson)
set(original "  'p/io_gprobe.c',\n")
string(FIND "${io_meson}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The upstream GProbe source declaration changed.")
endif()
string(REPLACE "${original}" "" io_meson "${io_meson}")
file(WRITE "${WORK_DIR}/r2gui-io-meson.build" "${io_meson}")
file(COPY_FILE "${WORK_DIR}/r2gui-io-meson.build"
  "${upstream}/libr/io/meson.build" ONLY_IF_DIFFERENT)

file(WRITE "${WORK_DIR}/r2gui-meson.build" "${meson}")
file(COPY_FILE "${WORK_DIR}/r2gui-meson.build" "${upstream}/meson.build" ONLY_IF_DIFFERENT)
file(MAKE_DIRECTORY "${upstream}/r2gui")
set(ghidra_dir "${upstream}/r2gui/${R2GUI_GHIDRA_NAME}")
if(NOT EXISTS "${ghidra_dir}/config.h")
  file(REMOVE_RECURSE "${ghidra_dir}")
  file(ARCHIVE_EXTRACT INPUT "${ghidra_archive}" DESTINATION "${upstream}/r2gui")
  set(R2GHIDRA_VERSION "${R2GUI_GHIDRA_VERSION}")
  configure_file("${ghidra_dir}/config.h.acr" "${ghidra_dir}/config.h" @ONLY)
endif()

# The bridge sets sleighhome to its private directory immediately after plugin
# registration. Skip the upstream search of the machine's plugin folders.
set(ghidra_core "${ghidra_dir}/src/core_ghidra.cpp")
set(ghidra_core_pristine "${ghidra_dir}/core_ghidra.cpp.upstream")
if(NOT EXISTS "${ghidra_core_pristine}")
  file(COPY_FILE "${ghidra_core}" "${ghidra_core_pristine}")
endif()
file(READ "${ghidra_core_pristine}" ghidra_core_source)
set(original [=[static void SetInitialSleighHome(RConfig *cfg) {
	if (!cfg_var_sleighhome.GetString (cfg).empty()) {
		return;
	}
	try {
		std::string path = SleighAsm::getSleighHome (cfg);
		cfg_var_sleighhome.Set (cfg, path.c_str ());
	} catch (LowlevelError &err) {
		// eprintf ("Cannot find sleigh in the default path\n");
	}
}

]=])
string(FIND "${ghidra_core_source}" "${original}" offset)
if(offset LESS 0)
  message(FATAL_ERROR "The r2ghidra Sleigh initialization changed.")
endif()
string(REPLACE "${original}" "" ghidra_core_source "${ghidra_core_source}")
string(REPLACE [=[	SetInitialSleighHome (cfg);
]=] "" ghidra_core_source "${ghidra_core_source}")
file(WRITE "${WORK_DIR}/r2gui-core_ghidra.cpp" "${ghidra_core_source}")
file(COPY_FILE "${WORK_DIR}/r2gui-core_ghidra.cpp" "${ghidra_core}" ONLY_IF_DIFFERENT)

file(COPY_FILE "${NATIVE_SOURCE_DIR}/cmake/R2Ghidra.meson.build"
  "${upstream}/r2gui/meson.build" ONLY_IF_DIFFERENT)
foreach(name IN ITEMS r2gui.c r2gui.h r2gui.map bundle_sleigh.py)
  file(COPY_FILE "${NATIVE_SOURCE_DIR}/${name}" "${upstream}/r2gui/${name}" ONLY_IF_DIFFERENT)
endforeach()
