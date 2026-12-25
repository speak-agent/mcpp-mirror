# churn.py <seconds>: local sockets made and closed, some 1000 a second
import socket, sys, time
end = time.time() + float(sys.argv[1])
while time.time() < end:
    a, b = socket.socketpair()
    a.close(); b.close()
    time.sleep(0.001)
