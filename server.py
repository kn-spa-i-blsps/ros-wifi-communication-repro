import rclpy
from std_srvs.srv import Trigger
rclpy.init()
n = rclpy.create_node('repro_server')
n.create_service(Trigger, '/repro_trig', lambda req, res: (setattr(res, 'success', True), res)[1])
print('server up', flush=True)
rclpy.spin(n)
