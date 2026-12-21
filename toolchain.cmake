set(CMAKE_SYSTEM_NAME Generic)
set(CMAKE_SYSTEM_PROCESSOR x86_64)

# Cross-compilation toolchain for bare metal x86_64
set(CMAKE_C_COMPILER ${PATH_TOOLCHAIN_DIR}/bin/x86_64-elf-gcc)
set(CMAKE_ASM_COMPILER ${PATH_TOOLCHAIN_DIR}/bin/x86_64-elf-ld)
set(CMAKE_OBJCOPY ${PATH_TOOLCHAIN_DIR}/bin/x86_64-elf-objcopy)
set(CMAKE_NASM ${PATH_TOOLCHAIN_DIR}/../nasm.exe || ${PATH_TOOLCHAIN_DIR}/bin/nasm)

# Target architecture
set(CMAKE_C_COMPILER_TARGET x86_64-elf)
set(CMAKE_ASM_COMPILER_TARGET x86_64-elf)

# Freestanding kernel settings
set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -ffreestanding -fno-pic -mno-red-zone -mcmodel=large -mno-mmx -mno-sse -mno-sse2 -Wa,--64")
set(CMAKE_ASM_FLAGS "${CMAKE_ASM_FLAGS} -f elf64")

# Explicitly disable default linker flags
set(CMAKE_EXE_LINKER_FLAGS "-nostdlib -nostartfiles -nodefaultlibs -T ${CMAKE_SOURCE_DIR}/boot/link.ld")
set(CMAKE_SHARED_LINKER_FLAGS "")
set(CMAKE_MODULE_LINKER_FLAGS "")
set(CMAKE_STATIC_LINKER_FLAGS "")

set(CMAKE_EXE_LINKER_FLAGS_INIT "")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "")
set(CMAKE_MODULE_LINKER_FLAGS_INIT "")
set(CMAKE_STATIC_LINKER_FLAGS_INIT "")

# Output directories
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)

# Prevent CMake from linking standard C library
set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -nostartfiles -nodefaultlibs")