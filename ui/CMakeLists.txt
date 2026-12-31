cmake_minimum_required(VERSION 3.22)
project(glassmusic-ui LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets Quick QuickControls2 Network)
qt_standard_project_setup(REQUIRES 6.5)

if(UNIX AND NOT APPLE)
    find_package(KF6WindowSystem QUIET)
endif()

qt_add_executable(glassmusic-ui
    src/main.cpp
    src/backend.h
    src/backend.cpp
)
qt_add_qml_module(glassmusic-ui
    URI GlassMusic
    VERSION 1.0
    QML_FILES qml/Main.qml
    RESOURCES assets/noise.png
)

target_link_libraries(glassmusic-ui PRIVATE
    Qt6::Core Qt6::Gui Qt6::Widgets Qt6::Quick Qt6::QuickControls2 Qt6::Network
)

if(KF6WindowSystem_FOUND)
    target_compile_definitions(glassmusic-ui PRIVATE HAVE_KF6_WS=1)
    target_link_libraries(glassmusic-ui PRIVATE KF6::WindowSystem)
endif()

if(WIN32)
    target_link_libraries(glassmusic-ui PRIVATE dwmapi)
    set_target_properties(glassmusic-ui PROPERTIES WIN32_EXECUTABLE TRUE)
endif()
