cmake_minimum_required(VERSION 3.21)
project(StrixLiving LANGUAGES CXX)

find_package(Qt6 REQUIRED COMPONENTS Quick)
qt_standard_project_setup(REQUIRES 6.8)

# The Rust half: libstrix_butler_face.a
set(BUTLER_FACE "" CACHE FILEPATH "The static library of ../face")

qt_add_qml_module(strixliving
    URI StrixLiving
    VERSION 1.0
    PLUGIN_TARGET strixliving
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/StrixLiving
    SOURCES livingbutler.h livingbutler.cpp
)
target_link_libraries(strixliving PRIVATE Qt6::Quick ${BUTLER_FACE})
target_compile_options(strixliving PRIVATE -Wall -Wextra)

install(TARGETS strixliving DESTINATION ${QML_DIR}/StrixLiving)
install(FILES ${CMAKE_BINARY_DIR}/StrixLiving/qmldir ${CMAKE_BINARY_DIR}/StrixLiving/strixliving.qmltypes
    DESTINATION ${QML_DIR}/StrixLiving)
