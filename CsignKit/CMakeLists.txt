cmake_minimum_required(VERSION 3.14)
project(csign LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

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
    set(OPENSSL_USE_STATIC_LIBS TRUE)
    find_package(OpenSSL REQUIRED)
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
