cmake_minimum_required(VERSION 3.22)
project(omagdrive VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2)

qt_standard_project_setup(REQUIRES 6.5)
if(COMMAND qt_policy)
  qt_policy(SET QTP0004 NEW)
endif()

qt_add_executable(omagdrive
  src/main.cpp
  src/ThemeManager.h
  src/ThemeManager.cpp
  src/DriveManager.h
  src/DriveManager.cpp
)

qt_add_qml_module(omagdrive
  URI OmaGDrive
  VERSION 1.0
  QML_FILES
    qml/Main.qml
    qml/LogoMark.qml
    qml/OnboardingView.qml
    qml/AccountDetailView.qml
    qml/AddAccountDialog.qml
    qml/ApiGuideDialog.qml
)

target_link_libraries(omagdrive PRIVATE
  Qt6::Core
  Qt6::Gui
  Qt6::Network
  Qt6::Qml
  Qt6::Quick
  Qt6::QuickControls2
)

install(TARGETS omagdrive RUNTIME DESTINATION bin)
install(FILES packaging/omagdrive.desktop DESTINATION share/applications)
install(FILES packaging/omagdrive.svg DESTINATION share/icons/hicolor/scalable/apps)
install(FILES bar-plugin/manifest.json bar-plugin/Panel.qml DESTINATION share/omagdrive/bar-plugin)
install(FILES folio-plugin/manifest.json folio-plugin/omagdrive.svg DESTINATION share/folio/plugins/omagdrive)
install(PROGRAMS folio-plugin/status folio-plugin/sync-action DESTINATION share/folio/plugins/omagdrive)
