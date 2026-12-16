#!/usr/bin/env python3
"""Odometria falsa para probar SLAMKit en la mesa, sin el chasis.

Publica nav_msgs/Odometry acumulada en /odom (por defecto 50 Hz; SLAMKit pide
> 20 Hz). Con linear/angular a 0 simula un robot quieto, suficiente para que
slamwared construya el mapa de lo que ve el lidar. Con velocidades distintas
de 0 integra un movimiento ficticio (el mapa saldra mal: solo para ver que la
pose se mueve).
"""
import math

import rclpy
from nav_msgs.msg import Odometry
from rclpy.node import Node


class FakeOdom(Node):
    def __init__(self):
        super().__init__('fake_odom')
        self.rate = self.declare_parameter('rate', 50.0).value
        self.vx = self.declare_parameter('linear', 0.0).value
        self.wz = self.declare_parameter('angular', 0.0).value
        self.frame = self.declare_parameter('frame_id', 'odom').value
        self.child = self.declare_parameter('child_frame_id', 'base_link').value
        self.pub = self.create_publisher(Odometry, 'odom', 10)
        self.x = self.y = self.th = 0.0
        self.dt = 1.0 / self.rate
        self.create_timer(self.dt, self.tick)
        self.get_logger().info(f'/odom falsa a {self.rate:.0f} Hz (v={self.vx} m/s, w={self.wz} rad/s)')

    def tick(self):
        self.th += self.wz * self.dt
        self.x += self.vx * math.cos(self.th) * self.dt
        self.y += self.vx * math.sin(self.th) * self.dt
        m = Odometry()
        m.header.stamp = self.get_clock().now().to_msg()
        m.header.frame_id = self.frame
        m.child_frame_id = self.child
        m.pose.pose.position.x = self.x
        m.pose.pose.position.y = self.y
        m.pose.pose.orientation.z = math.sin(self.th / 2.0)
        m.pose.pose.orientation.w = math.cos(self.th / 2.0)
        m.twist.twist.linear.x = self.vx
        m.twist.twist.angular.z = self.wz
        self.pub.publish(m)


def main():
    rclpy.init()
    node = FakeOdom()
    try:
        rclpy.spin(node)
    except KeyboardInterrupt:
        pass
    finally:
        node.destroy_node()
        rclpy.try_shutdown()


if __name__ == '__main__':
    main()
