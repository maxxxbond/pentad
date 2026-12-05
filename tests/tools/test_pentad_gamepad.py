import os
import struct
import tempfile
import unittest
from pathlib import Path

from tools import pentad_gamepad as gamepad

EV_KEY, EV_ABS = 0x01, 0x03


def event(kind, code, value):
    return gamepad.EVENT.pack(0, 0, kind, code, value)


def bitmap(*codes):
    """A sysfs key bitmap in native long words, most significant first."""
    bits = struct.calcsize('l') * 8
    words = [0] * (max(codes) // bits + 1)
    for code in codes:
        words[code // bits] |= 1 << (code % bits)
    return ' '.join(format(word, 'x') for word in reversed(words))


class Tree:
    """A fake /dev/input, /sys and /proc."""

    def __init__(self):
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        self.dev, self.sys, self.proc, self.run = root / 'dev', root / 'sys', root / 'proc', root / 'run'
        for path in (self.dev, self.sys / 'class' / 'input', self.sys / 'devices' / 'virtual' / 'input', self.proc, self.run):
            path.mkdir(parents=True)

    def device(self, node, name, keys, virtual=False, bus='pci0000:00'):
        parent = self.sys / 'devices' / ('virtual' if virtual else bus) / 'input' / (node + '-device')
        (parent / 'capabilities').mkdir(parents=True)
        (parent / 'capabilities' / 'key').write_text(keys + '\n')
        (parent / 'name').write_text(name + '\n')
        (self.sys / 'class' / 'input' / node).mkdir()
        os.symlink(parent, self.sys / 'class' / 'input' / node / 'device')
        (self.dev / node).write_bytes(b'')

    def process(self, pid, comm):
        (self.proc / str(pid)).mkdir()
        (self.proc / str(pid) / 'comm').write_text(comm + '\n')

    def reader(self):
        messages = []
        reader = gamepad.Reader(str(self.dev), str(self.sys), str(self.proc), str(self.run), messages.append)
        return reader, messages


class GamepadTests(unittest.TestCase):
    def setUp(self):
        self.tree = Tree()
        self.addCleanup(self.tree.temp.cleanup)

    def test_reads_capability_bitmaps(self):
        self.assertTrue(gamepad.has_key(bitmap(0x130, 0x13c), 0x130))
        self.assertFalse(gamepad.has_key(bitmap(0x110, 0x111), 0x130), 'a mouse has buttons, not a face button')
        self.assertFalse(gamepad.has_key('', 0x130))
        self.assertFalse(gamepad.has_key('zz', 0x130))

    def test_finds_gamepads_and_skips_keyboards_and_virtual_copies(self):
        self.tree.device('event3', 'Wireless Controller', bitmap(0x130, 0x131))
        self.tree.device('event4', 'Keyboard', bitmap(30, 31))
        self.tree.device('event5', 'Steam Virtual Gamepad', bitmap(0x130), virtual=True)
        reader, messages = self.tree.reader()
        reader.scan()
        self.assertEqual(sorted(reader.pads), ['event3'])
        self.assertEqual(messages, [{'event': 'devices', 'count': 1, 'names': ['Wireless Controller'], 'denied': 0}])
        reader.scan()
        self.assertEqual(len(messages), 1, 'an unchanged list is not reported again')
        os.remove(self.tree.dev / 'event3')
        reader.scan()
        self.assertEqual(messages[-1], {'event': 'devices', 'count': 0, 'names': [], 'denied': 0})

    def test_finds_bluetooth_pads_behind_uhid(self):
        self.tree.device('event30', 'DualSense Wireless Controller', bitmap(0x130, 0x13c), bus='virtual/misc/uhid/0005:054C:0CE6.000E')
        self.tree.device('event5', 'Steam Virtual Gamepad', bitmap(0x130), virtual=True)
        reader, messages = self.tree.reader()
        reader.scan()
        self.assertEqual(sorted(reader.pads), ['event30'])

    def test_counts_pads_it_may_not_open(self):
        self.tree.device('event3', 'Pad', bitmap(0x130))
        os.chmod(self.tree.dev / 'event3', 0)
        if os.access(self.tree.dev / 'event3', os.R_OK):
            self.skipTest('running as root')
        reader, messages = self.tree.reader()
        reader.scan()
        self.assertEqual(messages[-1]['denied'], 1)

    def test_reports_buttons_and_the_hat_as_presses_and_releases(self):
        self.tree.device('event3', 'Pad', bitmap(0x130))
        reader, messages = self.tree.reader()
        reader.scan()
        messages.clear()
        reader.changes('event3', event(EV_KEY, 0x130, 1) + event(EV_KEY, 0x130, 2) + event(EV_KEY, 0x130, 0)
                       + event(EV_ABS, gamepad.ABS_HAT0Y, -1) + event(EV_ABS, gamepad.ABS_HAT0Y, 1) + event(EV_ABS, gamepad.ABS_HAT0Y, 0))
        self.assertEqual(messages, [
            {'event': 'press', 'button': 'a', 'locked': False},
            {'event': 'release', 'button': 'a'},
            {'event': 'press', 'button': 'up', 'locked': False},
            {'event': 'release', 'button': 'up'},
            {'event': 'press', 'button': 'down', 'locked': False},
            {'event': 'release', 'button': 'down'},
        ])

    def test_the_stick_counts_past_three_fifths_and_lets_go_below_a_third(self):
        pad = gamepad.Pad(-1, 'Pad')
        pad.ranges = {gamepad.ABS_X: (-32768, 32767), gamepad.ABS_Y: (0, 255)}
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, 15000), [])
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, 25000), [('right', True)])
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, 15000), [], 'still held above the release point')
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, 5000), [('right', False)])
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_Y, 10), [('up', True)], 'a 0..255 axis is centred at 127.5')
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_Y, 250), [('up', False), ('down', True)])

    def test_the_hat_and_the_stick_hold_one_direction_together(self):
        pad = gamepad.Pad(-1, 'Pad')
        pad.ranges = {gamepad.ABS_X: (-100, 100)}
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_HAT0X, -1), [('left', True)])
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, -90), [])
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_HAT0X, 0), [], 'the stick still holds it')
        self.assertEqual(pad.feed(EV_ABS, gamepad.ABS_X, 0), [('left', False)])

    def test_marks_presses_behind_a_lock_and_whether_steam_owns_the_guide_button(self):
        self.tree.device('event3', 'Pad', bitmap(0x130))
        reader, messages = self.tree.reader()
        reader.scan()
        self.tree.process(10, 'steam')
        reader.changes('event3', event(EV_KEY, 0x13c, 1))
        self.assertEqual(messages[-1], {'event': 'press', 'button': 'guide', 'locked': False, 'steam': True})
        (self.tree.run / 'pentad-lock.state').write_text('locked')
        reader.changes('event3', event(EV_KEY, 0x130, 1))
        self.assertTrue(messages[-1]['locked'])
        (self.tree.run / 'pentad-lock.state').write_text('unlocked')
        self.tree.process(11, 'hyprlock')
        reader.changes('event3', event(EV_KEY, 0x131, 1))
        self.assertEqual(messages[-1], {'event': 'press', 'button': 'b', 'locked': True})

    def test_a_pad_that_goes_away_lets_go_of_its_buttons(self):
        self.tree.device('event3', 'Pad', bitmap(0x130))
        reader, messages = self.tree.reader()
        reader.scan()
        reader.changes('event3', event(EV_KEY, 0x13a, 1))
        os.remove(self.tree.dev / 'event3')
        reader.scan()
        self.assertIn({'event': 'release', 'button': 'view'}, messages)


if __name__ == '__main__':
    unittest.main()
