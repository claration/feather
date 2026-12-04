cmake_minimum_required(VERSION 3.14)
project(csign CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(OPENSSL_USE_STATIC_LIBS TRUE)

find_package(OpenSSL REQUIRED)
find_package(ZLIB REQUIRED)
find_package(Threads REQUIRED)

add_library(csign src/plist.cpp src/node.cpp src/macho.cpp src/crypto.cpp src/signer.cpp src/png.cpp src/appinfo.cpp)
target_include_directories(csign PUBLIC include)
target_link_libraries(csign PUBLIC OpenSSL::Crypto ZLIB::ZLIB Threads::Threads)
if(NOT MSVC)
    target_compile_options(csign PUBLIC -fno-exceptions)
endif()

add_executable(csign-cli src/main.cpp)
set_target_properties(csign-cli PROPERTIES OUTPUT_NAME csign)
target_link_libraries(csign-cli PRIVATE csign)

include(CTest)
if(BUILD_TESTING)
    find_package(Python3 COMPONENTS Interpreter)
    if(Python3_Interpreter_FOUND)
        add_test(NAME signing-integration
                 COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/tests/test_sign.py $<TARGET_FILE:csign-cli>)
    endif()
endif()
