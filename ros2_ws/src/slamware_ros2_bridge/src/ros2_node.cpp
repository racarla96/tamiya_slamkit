// Puerto a ROS 2 de ros1_node.cpp (slamware_ros_bridge, SLAMTEC, BSD).
// La logica de odometria/dead-reckoning y de conversion de scan es la misma;
// solo cambia la capa de ROS.
#include "ros2_node.h"
#include <rpos/core/angle_math.h>
#include <rpos/system/util/time_util.h>
#include <tf2/LinearMath/Quaternion.h>
#include <tf2/LinearMath/Matrix3x3.h>
#include <tf2_geometry_msgs/tf2_geometry_msgs.hpp>
#include <cmath>

namespace rp { namespace slamware { namespace utils {

    Ros2Node::Ros2Node(int argc, char** argv, const std::string& nodeName)
        : startupSteadyTime_(0)
        , isOdometry_(true)
        , odomTimestamp_(0)
        , initEstimationFlag_(true)
    {
        if (!rclcpp::ok())
            rclcpp::init(argc, argv);
        node_ = std::make_shared<rclcpp::Node>(nodeName);
        pose_.setIdentity();
        prePose_.setIdentity();
        generateTimeOffset_();
    }

    Ros2Node::~Ros2Node()
    {
        clear();
    }

    void Ros2Node::clear()
    {
        subLaserScan_.reset();
        subOdometry_.reset();
        subDeadReckon_.reset();
        pubVelocity_.reset();
    }

    void Ros2Node::initConfig(RosNodeConfig& cfg)
    {
        cfg.scan_sub_topic = node_->declare_parameter<std::string>("scan_sub_topic", cfg.scan_sub_topic);
        cfg.odometry_sub_topic = node_->declare_parameter<std::string>("odometry_sub_topic", cfg.odometry_sub_topic);
        cfg.is_accumulated_odometry = node_->declare_parameter<bool>("is_accumulated_odometry", cfg.is_accumulated_odometry);
        cfg.velocity_pub_topic = node_->declare_parameter<std::string>("velocity_pub_topic", cfg.velocity_pub_topic);
        cfg.enable_shared_memory_lidar = false;
    }

    void Ros2Node::subscribe(std::string& msgTopic, std::uint32_t queueSize, MsgType msgType)
    {
        // Best effort acepta tanto publicadores reliable como best effort.
        auto qos = rclcpp::QoS(rclcpp::KeepLast(queueSize)).best_effort();
        if (msgType == MsgTypeScan)
        {
            subLaserScan_ = node_->create_subscription<sensor_msgs::msg::LaserScan>(
                msgTopic, rclcpp::SensorDataQoS(),
                std::bind(&Ros2Node::laserScanCallback_, this, std::placeholders::_1));
        }
        else if (msgType == MsgTypeOdometry)
        {
            subOdometry_ = node_->create_subscription<nav_msgs::msg::Odometry>(
                msgTopic, qos,
                std::bind(&Ros2Node::odometryCallback_, this, std::placeholders::_1));
            isOdometry_ = true;
            RCLCPP_INFO(node_->get_logger(), "subscribe odometry topic: %s", msgTopic.c_str());
        }
        else if (msgType == MsgTypeDeadreckon)
        {
            subDeadReckon_ = node_->create_subscription<geometry_msgs::msg::Vector3Stamped>(
                msgTopic, qos,
                std::bind(&Ros2Node::deadReckonCallback_, this, std::placeholders::_1));
            isOdometry_ = false;
            RCLCPP_INFO(node_->get_logger(), "subscribe deadreckon topic: %s", msgTopic.c_str());
        }
    }

    void Ros2Node::spin(bool isOnce)
    {
        if (isOnce)
            rclcpp::spin_some(node_);
        else
            rclcpp::spin(node_);
    }

    bool Ros2Node::getLaserScan(rpos::message::lidar::LidarScan& /*lidarData*/)
    {
        RCLCPP_ERROR(node_->get_logger(), "ros rplidar is callback mode, this function should never be called");
        return false;
    }

    rpos::core::Vector3f Ros2Node::getDeadReckon(uint64_t& timestamp)
    {
        double dx = 0.0;
        double dy = 0.0;
        double dyaw = 0.0;
        if (isOdometry_)
        {
            std::lock_guard<std::mutex> lkGuard(poseDataLock_);
            if (initEstimationFlag_)
            {
                initEstimationFlag_ = false;
            }
            else
            {
                tf2::Transform trans = prePose_.inverseTimes(pose_);
                dx = trans.getOrigin().getX();
                dy = trans.getOrigin().getY();
                double roll, pitch;
                trans.getBasis().getRPY(roll, pitch, dyaw);
            }
            prePose_ = pose_;
            timestamp = odomTimestamp_;
        }
        else
        {
            std::vector<rpos::core::Vector3f> deadreckons;
            {
                std::lock_guard<std::mutex> lkGuard(poseDataLock_);
                deadreckons.swap(deadreckon_);
                timestamp = odomTimestamp_;
            }
            for (auto odom : deadreckons)
            {
                double cosTheta = std::cos(dyaw);
                double sinTheta = std::sin(dyaw);
                dx += odom.x() * cosTheta - odom.y() * sinTheta;
                dy += odom.x() * sinTheta + odom.y() * cosTheta;
                dyaw += odom.z();
            }
        }
        dyaw = rpos::core::constraitRadNegativePiToPi(dyaw);
        return rpos::core::Vector3f(dx, dy, dyaw);
    }

    void Ros2Node::laserScanCallback_(const sensor_msgs::msg::LaserScan::ConstSharedPtr msg)
    {
        if (!lidarDevice_)
            return;
        int count = msg->time_increment > 0.0f ? static_cast<int>(msg->scan_time / msg->time_increment)
                                               : static_cast<int>(msg->ranges.size());
        count = std::min<int>(count, msg->ranges.size());

        rpos::message::lidar::LidarScan laserScan;
        for (int i = 0; i < count; i++)
        {
            if (msg->ranges[i] < msg->range_min || msg->ranges[i] > msg->range_max)
                continue;
            float rad = rpos::core::constraitRadZeroTo2Pi(msg->angle_min + msg->angle_increment * i + M_PI); // RPlidar ROS SDK inverse all the data
            rpos::message::lidar::LidarScanPoint lidarPoint;
            lidarPoint.dist = msg->ranges[i];
            lidarPoint.angle = rpos::core::rad2deg(rad);
            lidarPoint.valid = true;
            lidarPoint.layer = "";
            laserScan.push_back(lidarPoint);
        }
        lidarDevice_->onScanDataReceived(std::move(laserScan));
    }

    void Ros2Node::odometryCallback_(const nav_msgs::msg::Odometry::ConstSharedPtr msg)
    {
        tf2::Transform pose;
        pose.setOrigin(tf2::Vector3(msg->pose.pose.position.x, msg->pose.pose.position.y, msg->pose.pose.position.z));
        tf2::Quaternion quat;
        tf2::fromMsg(msg->pose.pose.orientation, quat);
        pose.setRotation(quat);
        std::lock_guard<std::mutex> lkGuard(poseDataLock_);
        pose_ = pose;
        odomTimestamp_ = stampToSteadyMs_(msg->header.stamp);
    }

    void Ros2Node::deadReckonCallback_(const geometry_msgs::msg::Vector3Stamped::ConstSharedPtr msg)
    {
        std::lock_guard<std::mutex> lkGuard(poseDataLock_);
        deadreckon_.emplace_back(msg->vector.x, msg->vector.y, msg->vector.z);
        odomTimestamp_ = stampToSteadyMs_(msg->header.stamp);
    }

    uint64_t Ros2Node::stampToSteadyMs_(const builtin_interfaces::msg::Time& stamp) const
    {
        // Igual que en ROS1: se traslada el stamp del mensaje al reloj
        // monotono de rpos usando el offset tomado al arrancar.
        const rclcpp::Time t(stamp, startupSystemTime_.get_clock_type());
        const int64_t dtNs = (t - startupSystemTime_).nanoseconds();
        return static_cast<uint64_t>(static_cast<int64_t>(startupSteadyTime_) + dtNs / 1000000);
    }

    void Ros2Node::generateTimeOffset_()
    {
        startupSystemTime_ = node_->now();
        startupSteadyTime_ = rpos::system::util::high_resolution_clock::get_time_in_ms();
    }

}}}
