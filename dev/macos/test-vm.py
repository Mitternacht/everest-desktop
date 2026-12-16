"""Focused controller regressions using real loopback sockets, without a VM."""

import errno
import importlib.util
from pathlib import Path
import socket
import sys
import unittest

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("desktop_vm_controller", Path(__file__).with_name("vm.py"))
controller = importlib.util.module_from_spec(spec)
spec.loader.exec_module(controller)


class SshPortTests(unittest.TestCase):
  def test_unused_loopback_port_is_available(self):
    with socket.socket() as listener:
      listener.bind(("127.0.0.1", 0))
      port = listener.getsockname()[1]
    controller.ensure_ssh_port_available(port)

  def test_live_listener_is_rejected_even_with_reuse_enabled(self):
    with socket.socket() as listener:
      listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
      listener.bind(("127.0.0.1", 0))
      listener.listen(1)
      port = listener.getsockname()[1]
      with self.assertRaisesRegex(controller.VmError, f"SSH port {port} is in use"):
        controller.ensure_ssh_port_available(port)

  def test_old_accepted_connection_does_not_block_restart(self):
    with socket.socket() as listener, socket.socket() as client:
      listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
      listener.bind(("127.0.0.1", 0))
      listener.listen(1)
      port = listener.getsockname()[1]
      client.connect(("127.0.0.1", port))
      connection, _ = listener.accept()
      # The server sends FIN first, leaving its port in TIME_WAIT when the
      # peer acknowledges and closes. This reproduces the stopped QEMU case.
      connection.close()
      self.assertEqual(client.recv(1), b"")
    with socket.socket() as plain_probe:
      with self.assertRaises(OSError) as failure:
        plain_probe.bind(("127.0.0.1", port))
      self.assertEqual(failure.exception.errno, errno.EADDRINUSE)
    controller.ensure_ssh_port_available(port)


if __name__ == "__main__":
  unittest.main()
