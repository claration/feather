# =========================
# MARK: INSTALL
# =========================

if(LINUX AND NOT MINGW)
    install(TARGETS csign-cli RUNTIME DESTINATION bin)
elseif(IOS)
    install(PROGRAMS "${CMAKE_CURRENT_BINARY_DIR}/Debug-iphoneos/csign.app/csign" DESTINATION bin)
elseif(APPLE)
    install(TARGETS csign-cli RUNTIME DESTINATION bin)
elseif(MINGW)
    install(TARGETS csign-cli
        RUNTIME DESTINATION .
    )

    install(FILES
        "${CMAKE_CURRENT_BINARY_DIR}/libstdc++-6.dll"
        "${CMAKE_CURRENT_BINARY_DIR}/libgcc_s_seh-1.dll"
        "${CMAKE_CURRENT_BINARY_DIR}/libwinpthread-1.dll"
        DESTINATION .
    )
endif()

set(CPACK_PACKAGE_NAME "csign")
set(CPACK_PACKAGE_VERSION "0")
set(CPACK_PACKAGE_FILE_NAME "csign")
set(CPACK_PACKAGING_INSTALL_PREFIX "/")
set(CPACK_INCLUDE_TOPLEVEL_DIRECTORY OFF)
set(CPACK_GENERATOR "TGZ")

set(CPACK_PACKAGE_DIRECTORY "${CMAKE_BINARY_DIR}")

include(CPack)