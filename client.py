import sys, time, rclpy
from std_srvs.srv import Trigger
rclpy.init()
n = rclpy.create_node('repro_client')
c = n.create_client(Trigger, '/repro_trig')
t0 = time.monotonic()
ok = c.wait_for_service(timeout_sec=float(sys.argv[1]) if len(sys.argv) > 1 else 15.0)
if not ok:
    print(f'RESULT: service NOT discovered after {time.monotonic()-t0:.1f}s', flush=True); sys.exit(1)
f = c.call_async(Trigger.Request()); rclpy.spin_until_future_complete(n, f, timeout_sec=5)
print(f'RESULT: discovered in {time.monotonic()-t0:.1f}s, call ' + ('OK' if f.done() and f.result().success else 'NO ANSWER'), flush=True)
