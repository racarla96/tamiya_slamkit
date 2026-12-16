cmake_minimum_required(VERSION 3.8)
project(slamware_ros2_bridge)

if(NOT CMAKE_CXX_STANDARD)
  set(CMAKE_CXX_STANDARD 17)
endif()

# Fuentes y SDK del fabricante (extraidos por scripts/setup_ros2_ws.sh desde
# slamware_ros_bridge-<arch>-gcc9.tar.gz). Llevan COLCON_IGNORE para que colcon
# no los trate como paquetes.
set(VENDOR_DIR ${CMAKE_CURRENT_SOURCE_DIR}/vendor)
set(VENDOR_BRIDGE ${VENDOR_DIR}/slamware_ros_bridge)
set(VENDOR_SDK ${VENDOR_DIR}/slamware_sdk)
if(NOT EXISTS ${VENDOR_SDK}/lib/librpos_framework.a OR NOT EXISTS ${VENDOR_BRIDGE}/src/devices_manager_service.cpp)
  message(FATAL_ERROR "Falta ${VENDOR_DIR}: ejecuta scripts/setup_ros2_ws.sh")
endif()

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(nav_msgs REQUIRED)
find_package(geometry_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)
find_package(tf2 REQUIRED)
find_package(tf2_geometry_msgs REQUIRED)
find_package(Threads REQUIRED)

add_executable(slamware_ros2_bridge_node
  # Codigo del fabricante, sin cambios (no depende de ROS):
  ${VENDOR_BRIDGE}/src/config.cpp
  ${VENDOR_BRIDGE}/src/devices_manager_service.cpp
  ${VENDOR_BRIDGE}/src/devices/ros_base.cpp
  ${VENDOR_BRIDGE}/src/devices/ros_rplidar.cpp
  # Capa ROS 2 propia (equivalente a ros1_node.cpp/ros_node_service.cpp/main.cpp):
  src/ros2_node.cpp
  src/ros2_node_service.cpp
  src/main.cpp
)
target_compile_definitions(slamware_ros2_bridge_node PRIVATE ROS_DISTRO_VERSION=2)
target_compile_options(slamware_ros2_bridge_node PRIVATE -Wno-deprecated-declarations)
target_include_directories(slamware_ros2_bridge_node PRIVATE
  include
  ${VENDOR_BRIDGE}/include
)
target_include_directories(slamware_ros2_bridge_node SYSTEM PRIVATE ${VENDOR_SDK}/include)
ament_target_dependencies(slamware_ros2_bridge_node
  rclcpp nav_msgs geometry_msgs sensor_msgs tf2 tf2_geometry_msgs)

set(L ${VENDOR_SDK}/lib)
target_link_libraries(slamware_ros2_bridge_node
  ${L}/libpseudo_device.a
  ${L}/liblibany2tcp_bridge.a
  ${L}/libslamware_sdp_driver.a
  ${L}/libserial_tcp_client.a
  ${L}/libinfra.a
  ${L}/librpos_robotplatforms_rpslamware.a
  ${L}/librpos_framework.a
  ${L}/libbase64.a
  ${L}/librlelib.a
  ${L}/libjsoncpp.a
  ${L}/libcurl.a
  ${L}/libcares.a
  ${L}/libssl.a
  ${L}/libcrypto.a
  ${L}/libboost_atomic.a
  ${L}/libboost_chrono.a
  ${L}/libboost_date_time.a
  ${L}/libboost_regex.a
  ${L}/libboost_filesystem.a
  ${L}/libboost_system.a
  ${L}/libboost_thread.a
  ${L}/libboost_random.a
  ${L}/libusb-1.0.a
  ${L}/libz.a
  Threads::Threads
  dl
  rt
)

install(TARGETS slamware_ros2_bridge_node DESTINATION lib/${PROJECT_NAME})
install(DIRECTORY launch config DESTINATION share/${PROJECT_NAME})

ament_package()
