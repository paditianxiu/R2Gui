cmake_minimum_required(VERSION 3.25)

# Meson builds both PIC radare2 objects and its native build-time utilities.
# Use the same configuration on Linux and Android apart from the cross file.
set(mode)
if(EXISTS "${BUILD_DIR}/build.ninja")
  set(mode --reconfigure)
endif()
set(cross_args)
if(CROSS_FILE)
  set(cross_args --cross-file "${CROSS_FILE}")
endif()
execute_process(
  COMMAND "${MESON}" setup ${mode} "${BUILD_DIR}" "${SOURCE_DIR}"
    ${cross_args} --backend=ninja --buildtype=release --wrap-mode=nodownload
    -Ddefault_library=static -Db_staticpic=true -Db_lundef=true
    -Dlibr=true -Dcli=disabled -Denable_tests=false -Dsdb_cgen=true
    -Dplugins=elf,pe,apple,dalvik,wasm,arm,x86
    -Dwant_zydis=false -Dwant_qjs=false -Dnogpl=true
    -Dwant_panels=false -Dwant_mmc=false -Duse_zip=false
    -Duse_webui=false -Duse_dylink=false -Duse_fork=false
    -Dnetwork=false -Ddebugger=false -Ddebugstuff=false
  COMMAND_ERROR_IS_FATAL ANY)
