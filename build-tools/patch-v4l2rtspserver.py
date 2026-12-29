#!/usr/bin/env python3
"""Fixed by AI (Claude): the video server that sometimes started without sound.

v4l2rtspserver-master cannot be built again here (it needs the SDK of Ingenic), so
this changes one instruction in the program itself.

ALSACapture::createNew() throws the microphone away when getFd() returns -1. With
the sound of the Ingenic library, which this camera uses, nobody ever gives that
variable (at 0x28 of the object) a value: only initAudio() does, not
initAudioIMP(). It holds whatever was in the memory before, sometimes -1, and then
the server runs without sound until it is started again.

At 0x44fd90, the empty delay slot of the call to initAudioIMP() in the
constructor:   nop   ->   sw $zero, 0x28($s0)

Usage: patch-v4l2rtspserver.py ../firmware_mod/bin/v4l2rtspserver-master
"""
import sys

OFFSET = 0x4FD90
CALL = bytes.fromhex("a43d110c")  # jal initAudioIMP, just before
OLD, NEW = bytes(4), bytes.fromhex("280000ae")

path = sys.argv[1]
data = bytearray(open(path, "rb").read())
if data[OFFSET - 4:OFFSET] != CALL:
    sys.exit("this is another version of the program: nothing changed")
if data[OFFSET:OFFSET + 4] == NEW:
    sys.exit("already patched")
if data[OFFSET:OFFSET + 4] != OLD:
    sys.exit("unexpected instruction: nothing changed")
data[OFFSET:OFFSET + 4] = NEW
open(path, "r+b").write(data)
print("patched")
