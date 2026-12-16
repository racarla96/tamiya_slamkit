"""Arranque de SLAMKit en el host (ROS 2 Jazzy).

  ros2 launch tamiya_slamkit_bringup slamkit.launch.py [fake_odom:=true] [rviz:=true]

Levanta:
  - slamware_ros2_bridge: entrega /odom a slamwared (TCP 9310, "ctrlbus").
    Debe estar arriba antes que slamwared; el contenedor slamkit_core espera
    a este puerto antes de arrancarlo.
  - slamware_ros_sdk_server_node: conecta a slamwared (TCP 1445) y publica
    mapa, pose, scan, etc.
  - TF estatico base_link -> laser (pose de instalacion del lidar; debe
    coincidir con lidar.installation_pose de config/slamware_customized.json).
  - fake_odom (opcional): /odom quieta para probar en la mesa.
"""
from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, IncludeLaunchDescription, TimerAction
from launch.conditions import IfCondition
from launch.launch_description_sources import AnyLaunchDescriptionSource
from launch.substitutions import LaunchConfiguration, PathJoinSubstitution
from launch_ros.actions import Node
from launch_ros.substitutions import FindPackageShare


def generate_launch_description():
    slamware_ip = LaunchConfiguration('slamware_ip')
    fake_odom = LaunchConfiguration('fake_odom')
    rviz = LaunchConfiguration('rviz')

    bridge = IncludeLaunchDescription(
        AnyLaunchDescriptionSource(PathJoinSubstitution(
            [FindPackageShare('slamware_ros2_bridge'), 'launch', 'slamware_ros2_bridge.launch.py'])))

    sdk = IncludeLaunchDescription(
        AnyLaunchDescriptionSource(PathJoinSubstitution(
            [FindPackageShare('slamware_ros_sdk'), 'launch', 'slamware_ros_sdk_server_node.xml'])),
        launch_arguments={'ip_address': slamware_ip}.items())

    laser_tf = Node(
        package='tf2_ros', executable='static_transform_publisher', name='base_to_laser',
        arguments=['--x', LaunchConfiguration('laser_x'), '--y', LaunchConfiguration('laser_y'),
                   '--z', LaunchConfiguration('laser_z'), '--yaw', LaunchConfiguration('laser_yaw'),
                   '--frame-id', 'base_link', '--child-frame-id', 'laser'])

    fake = Node(
        package='tamiya_slamkit_bringup', executable='fake_odom.py', name='fake_odom',
        condition=IfCondition(fake_odom), output='screen')

    rviz_node = Node(
        package='rviz2', executable='rviz2', name='rviz2', condition=IfCondition(rviz),
        arguments=['-d', PathJoinSubstitution(
            [FindPackageShare('tamiya_slamkit_bringup'), 'rviz', 'slamkit.rviz'])])

    return LaunchDescription([
        DeclareLaunchArgument('slamware_ip', default_value='127.0.0.1',
                              description='IP de slamwared (contenedor slamkit_core, red host)'),
        DeclareLaunchArgument('fake_odom', default_value='false',
                              description='Publicar /odom falsa (robot quieto) para pruebas sin chasis'),
        DeclareLaunchArgument('rviz', default_value='false'),
        DeclareLaunchArgument('laser_x', default_value='0.0'),
        DeclareLaunchArgument('laser_y', default_value='0.0'),
        DeclareLaunchArgument('laser_z', default_value='0.0'),
        DeclareLaunchArgument('laser_yaw', default_value='0.0'),
        fake,
        bridge,
        laser_tf,
        # slamwared tarda ~5 s en abrir el 1445 tras ver el ctrlbus; el nodo
        # del SDK reintenta solo, esto solo evita ruido de errores al inicio.
        TimerAction(period=3.0, actions=[sdk]),
        rviz_node,
    ])
