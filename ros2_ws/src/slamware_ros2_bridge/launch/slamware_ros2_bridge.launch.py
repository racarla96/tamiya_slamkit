from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument
from launch.substitutions import LaunchConfiguration, PathJoinSubstitution
from launch_ros.actions import Node
from launch_ros.substitutions import FindPackageShare


def generate_launch_description():
    params = LaunchConfiguration('params_file')
    return LaunchDescription([
        DeclareLaunchArgument(
            'params_file',
            default_value=PathJoinSubstitution(
                [FindPackageShare('slamware_ros2_bridge'), 'config', 'slamware_ros2_bridge.yaml'])),
        Node(
            package='slamware_ros2_bridge',
            executable='slamware_ros2_bridge_node',
            name='slamware_ros_bridge_node',
            output='screen',
            parameters=[params],
        ),
    ])
