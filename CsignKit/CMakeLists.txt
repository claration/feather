cmake_minimum_required(VERSION 3.14)

set(CROSS_HOST_TRIPLE "" CACHE STRING "Cross-compile target triple (e.g., x86_64-linux-musl)")

if(CROSS_HOST_TRIPLE MATCHES "musl")
    set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -static-libgcc -static-libstdc++" CACHE STRING "" FORCE)
    set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -static-libgcc -static-libstdc++" CACHE STRING "" FORCE)
endif()

project(csign LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(NOT IOS)
    set(CMAKE_OSX_DEPLOYMENT_TARGET "10.15")
else()
    set(CMAKE_OSX_DEPLOYMENT_TARGET "9.0")
endif()

# =========================
# SETUP & CROSS-COMPILATION
# =========================

if(MINGW)
    set(DEPS_PREFIX /mingw64)
elseif(CMAKE_SYSROOT)
    set(DEPS_PREFIX "${CMAKE_SYSROOT}/usr")
else()
    set(DEPS_PREFIX "${CMAKE_BINARY_DIR}/sysroot/usr/local")
endif()

set(CSIGN_CROSS_COMPILING FALSE)
if(NOT "${CROSS_HOST_TRIPLE}" STREQUAL "")
    set(CSIGN_CROSS_COMPILING TRUE)
    list(PREPEND CMAKE_PREFIX_PATH "${DEPS_PREFIX}")
    set(CMAKE_FIND_ROOT_PATH "${DEPS_PREFIX}")
    if(CMAKE_SYSROOT)
        list(APPEND CMAKE_FIND_ROOT_PATH "${CMAKE_SYSROOT}")
    endif()
    set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
    set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
    set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
endif()

# =========================
# TARGETS & DEPENDENCIES
# =========================

set(default_crypto openssl)
if(APPLE)
    set(default_crypto apple)
endif()

set(CSIGN_CRYPTO "${default_crypto}" CACHE STRING "Crypto backend: apple or openssl")
set_property(CACHE CSIGN_CRYPTO PROPERTY STRINGS apple openssl)

if(NOT CSIGN_CRYPTO STREQUAL "apple" AND NOT CSIGN_CRYPTO STREQUAL "openssl")
    message(FATAL_ERROR "Invalid CSIGN_CRYPTO='${CSIGN_CRYPTO}' (expected 'apple' or 'openssl')")
endif()

if(CSIGN_CRYPTO STREQUAL "apple" AND NOT APPLE)
    message(FATAL_ERROR "CSIGN_CRYPTO=apple requires an Apple platform")
endif()

find_package(ZLIB REQUIRED)
find_package(Threads REQUIRED)

add_library(csign
    src/plist.cpp
    src/node.cpp
    src/macho.cpp
    src/signer.cpp
    src/png.cpp
    src/appinfo.cpp
    src/crypto.cpp
    src/crypto/x509.cpp
    src/crypto/pkcs12.cpp
    src/crypto/backend_apple.cpp
    src/crypto/backend_openssl.cpp
)

target_include_directories(csign PUBLIC include)
target_link_libraries(csign PUBLIC
    ZLIB::ZLIB
    Threads::Threads
)

if(CSIGN_CRYPTO STREQUAL "openssl")
    if(CSIGN_CROSS_COMPILING)
        set(OPENSSL_USE_STATIC_LIBS TRUE)
        if(NOT DEFINED OPENSSL_ROOT_DIR AND EXISTS "${DEPS_PREFIX}/include/openssl/ssl.h")
            set(OPENSSL_ROOT_DIR "${DEPS_PREFIX}")
        endif()
        target_compile_options(csign PRIVATE "-static")
        target_link_options(csign PRIVATE "-static")
    elseif(UNIX AND NOT APPLE AND EXISTS "/usr/lib64/libcrypto.so" AND NOT DEFINED OPENSSL_ROOT_DIR)
        set(OPENSSL_ROOT_DIR "/usr" CACHE PATH "OpenSSL root directory")
    endif()

    find_package(OpenSSL CONFIG QUIET)
    if(NOT OpenSSL_FOUND)
        find_package(OpenSSL REQUIRED)
    endif()

    target_compile_definitions(csign PRIVATE CSIGN_USE_OPENSSL)
    target_link_libraries(csign PRIVATE OpenSSL::Crypto)
else()
    target_link_libraries(csign PRIVATE "-framework Security" "-framework CoreFoundation")
endif()

if(NOT MSVC)
    target_compile_options(csign PRIVATE -fno-exceptions)
endif()

add_executable(csign-cli src/main.cpp)
set_target_properties(csign-cli PROPERTIES OUTPUT_NAME csign)
target_link_libraries(csign-cli PRIVATE csign)

# =========================
# INSTALL
# =========================

include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/BuildInstall.cmake")