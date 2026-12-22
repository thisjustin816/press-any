#!/usr/bin/env python3
"""Writes a Game Boy Advance image's header checksum and pads the image to a power of two.

usage: header.py IMAGE [GAME_CODE]
"""
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
image = bytearray(path.read_bytes())
if len(sys.argv) > 2:
    image[0xAC:0xB0] = sys.argv[2].encode("ascii")
image[0xBD] = (-sum(image[0xA0:0xBD]) - 0x19) & 0xFF
size = 1024
while size < len(image):
    size *= 2
path.write_bytes(image + bytes(size - len(image)))
