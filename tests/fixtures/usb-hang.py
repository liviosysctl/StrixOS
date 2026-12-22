"""USB devices that misbehave, for tests/usb-vm.nix: QEMU plugs them into the machine over the
usbredir protocol. `UsbDevice(port)` is found by the controller and never
answers a request, as a device whose firmware hangs; with seconds it answers that late."""

import socket
import struct
import threading
import time

HELLO, CONNECT, INTERFACES, ENDPOINTS = 0, 1, 4, 5
SET_CONFIGURATION, CONFIGURATION_STATUS, CONTROL = 6, 8, 100
# What QEMU asks for behind an xHCI controller: device version, packet sizes, 64 bit ids, 32 bit lengths
CAPABILITIES = 1 << 1 | 1 << 4 | 1 << 5 | 1 << 6
FULL_SPEED, HIGH_SPEED = 1, 2
VENDOR, PRODUCT = 0x1209, 0x0001
DEVICE = struct.pack("<BBHBBBBHHHBBBB", 18, 1, 0x0200, 0, 0, 0, 64, VENDOR, PRODUCT, 0x0100, 0, 0, 0, 1)
CONFIGURATION = struct.pack("<BBHBBBBB", 9, 2, 18, 1, 1, 0, 0x80, 50)
INTERFACE = struct.pack("<BBBBBBBBB", 9, 4, 0, 0, 0, 0xFF, 0, 0, 0)


class UsbDevice:
    def __init__(self, port, speed=HIGH_SPEED, answer_after=None):
        self.speed = speed
        self.answer_after = answer_after
        self.lock = threading.Lock()
        self.server = socket.create_server(("127.0.0.1", port))
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            self.peer, _ = self.server.accept()
            try:
                self.talk()
            except (ConnectionError, OSError):
                pass

    def receive(self, length):
        data = b""
        while len(data) < length:
            part = self.peer.recv(length - len(data))
            if not part:
                raise ConnectionError
            data += part
        return data

    def send(self, kind, data, ident=0):
        with self.lock:
            self.peer.sendall(struct.pack("<IIQ", kind, len(data), ident) + data)

    def talk(self):
        # The greetings still have ids of 32 bits
        _, length, _ = struct.unpack("<III", self.receive(12))
        self.receive(length)
        hello = b"usb-hang".ljust(64, b"\0") + struct.pack("<I", CAPABILITIES)
        self.peer.sendall(struct.pack("<III", HELLO, len(hello), 0) + hello)

        one_vendor_interface = struct.pack("<I", 1) + bytes(32) + b"\xff" + bytes(31) + bytes(64)
        self.send(INTERFACES, one_vendor_interface)
        # Only the control endpoint, out and in
        kinds = (b"\x00" + b"\xff" * 15) * 2
        self.send(ENDPOINTS, kinds + bytes(64) + struct.pack("<32H", *([64] + [0] * 15) * 2))
        self.send(CONNECT, struct.pack("<BBBBHHH", self.speed, 0, 0, 0, VENDOR, PRODUCT, 0x0100))

        while True:
            kind, length, ident = struct.unpack("<IIQ", self.receive(16))
            data = self.receive(length)
            if self.answer_after is not None:
                threading.Thread(target=self.answer, args=(kind, ident, data), daemon=True).start()

    def answer(self, kind, ident, data):
        if kind == SET_CONFIGURATION:
            self.send(CONFIGURATION_STATUS, struct.pack("<BB", 0, data[0]), ident)
        if kind != CONTROL:
            return
        endpoint, request, request_type, _, value, index, length = struct.unpack("<BBBBHHH", data[:10])
        reply, stall = b"", 0
        if request == 6 and value >> 8 == 1:
            time.sleep(self.answer_after)
            reply = DEVICE[:length]
        elif request == 6 and value >> 8 == 2:
            reply = (CONFIGURATION + INTERFACE)[:length]
        elif request_type & 0x80:
            stall = 4
        header = struct.pack("<BBBBHHH", endpoint, request, request_type, stall, value, index, len(reply))
        self.send(CONTROL, header + reply, ident)
