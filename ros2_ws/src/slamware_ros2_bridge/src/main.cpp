// Puerto a ROS 2 de main.cpp (slamware_ros_bridge, SLAMTEC, BSD).
#include "devices_manager_service.h"
#include "ros_node_service.h"
#include "ros2_node.h"
#include <rpos/system/util/log.h>
#include <rpos/context/application_context.h>
#include <boost/make_shared.hpp>
#include <cstdio>
#include <cstdlib>

rpos::context::ApplicationContext context;

int main(int argc, char** argv)
{
    auto logManager = rpos::system::util::LogManager::defaultManager();
    logManager->addConsoleAppender();

    using Service = rp::slamware::utils::RosNodeService<rp::slamware::utils::Ros2Node>;
    auto rosNodeService = boost::make_shared<Service>(argc, argv);
    context.addService(rosNodeService);

    auto deviceManagerService = boost::make_shared<rp::slamware::utils::DevicesManagerService>();
    context.addService(deviceManagerService);
    context.startServices();

    rosNodeService->spin();

    context.stopServices();
    rclcpp::shutdown();
    // Los destructores de estaticos de las libs de SLAMTEC (contexto global,
    // hilos de dispositivos) dan segfault/cuelgue tras rclcpp::shutdown().
    // Todo esta ya parado: salimos sin ejecutarlos.
    std::fflush(nullptr);
    std::_Exit(0);
}
