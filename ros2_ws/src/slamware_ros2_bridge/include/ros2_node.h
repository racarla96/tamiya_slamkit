#pragma once
// Equivalente ROS 2 de ros1_node.h (slamware_ros_bridge de SLAMTEC). Misma
// interfaz que espera RosNodeService<T>, para reutilizar sin cambios el resto
// del codigo del fabricante (DevicesManagerService, RosBaseDevice, ...).

#include "config.h"
#include <rp/slamware/utils/pseudo_rplidar_device.h>
#include <rp/slamware/utils/pseudo_base_device.h>
#include <rpos/message/lidar_messages.h>
#include <rpos/message/base_messages.h>
#include <rpos/core/pose.h>
#include <boost/shared_ptr.hpp>

#include <rclcpp/rclcpp.hpp>
#include <sensor_msgs/msg/laser_scan.hpp>
#include <nav_msgs/msg/odometry.hpp>
#include <geometry_msgs/msg/twist.hpp>
#include <geometry_msgs/msg/vector3_stamped.hpp>
#include <tf2/LinearMath/Transform.h>

#include <mutex>
#include <vector>

namespace rp { namespace slamware { namespace utils {

    class Ros2Node
    {
    public:
        Ros2Node(int argc, char** argv, const std::string& nodeName);
        ~Ros2Node();

        void initConfig(RosNodeConfig& cfg);
        void subscribe(std::string& msgTopic, std::uint32_t queueSize, MsgType msgType);
        void spin(bool isOnce);
        void clear();

        template <typename msgT>
        void advertise(std::string& msgTopic, std::uint32_t queueSize, MsgType msgType)
        {
            if (msgType == MsgTypeVelocity)
                pubVelocity_ = node_->create_publisher<msgT>(msgTopic, queueSize);
        }

        template <typename msgT>
        void publish(const msgT& msg, MsgType msgType)
        {
            if (msgType == MsgTypeVelocity && pubVelocity_)
                pubVelocity_->publish(msg);
        }

        bool getLaserScan(rpos::message::lidar::LidarScan& lidarData);
        rpos::core::Vector3f getDeadReckon(uint64_t& timestamp);
        void registerLidarDevice(boost::shared_ptr<PseudoRPLidarDevice> lidarDevice) { lidarDevice_ = lidarDevice; }
        void registerBaseDevice(boost::shared_ptr<PseudoBaseDevice> baseDevice) { baseDevice_ = baseDevice; }

    private:
        void laserScanCallback_(const sensor_msgs::msg::LaserScan::ConstSharedPtr msg);
        void odometryCallback_(const nav_msgs::msg::Odometry::ConstSharedPtr msg);
        void deadReckonCallback_(const geometry_msgs::msg::Vector3Stamped::ConstSharedPtr msg);
        uint64_t stampToSteadyMs_(const builtin_interfaces::msg::Time& stamp) const;
        void generateTimeOffset_();

        rclcpp::Node::SharedPtr node_;
        rclcpp::Subscription<sensor_msgs::msg::LaserScan>::SharedPtr subLaserScan_;
        rclcpp::Subscription<nav_msgs::msg::Odometry>::SharedPtr subOdometry_;
        rclcpp::Subscription<geometry_msgs::msg::Vector3Stamped>::SharedPtr subDeadReckon_;
        rclcpp::Publisher<geometry_msgs::msg::Twist>::SharedPtr pubVelocity_;

        rclcpp::Time startupSystemTime_;
        uint64_t startupSteadyTime_;

        bool isOdometry_;
        std::mutex poseDataLock_;
        uint64_t odomTimestamp_;
        bool initEstimationFlag_;
        tf2::Transform pose_;
        tf2::Transform prePose_;
        std::vector<rpos::core::Vector3f> deadreckon_;

        boost::shared_ptr<PseudoRPLidarDevice> lidarDevice_;
        boost::shared_ptr<PseudoBaseDevice> baseDevice_;
    };

}}}
