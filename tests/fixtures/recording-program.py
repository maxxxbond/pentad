#!/usr/bin/python3
import json, os, pathlib, signal, sys, time
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
root = pathlib.Path(os.environ['FAKE_RECORDING_ROOT'])
with (root / 'calls').open('a') as log:
    log.write(json.dumps([name] + args) + '\n')
if name == 'pactl':
    if args[-2:] == ['list', 'sources']:
        values = [{'name': 'speakers.monitor', 'description': 'Speakers', 'monitor_of_sink': 1}]
        if not (root / 'removed').exists():
            values.append({'name': 'mic ; $(literal)', 'description': 'USB microphone', 'monitor_of_sink': None})
        print(json.dumps(values))
    elif args == ['get-default-sink']: print('speakers')
    elif args == ['get-default-source']: print('mic ; $(literal)')
    sys.exit(0)
if (root / 'fail-start').exists(): sys.exit(1)
output = pathlib.Path(args[args.index('-f') + 1] if name == 'wf-recorder' else args[-1])
output.write_bytes(b'fake-media')
if name == 'ffmpeg' and 'pulse' not in args:
    sys.exit(1 if (root / 'fail-mix').exists() else 0)
def done(signum, frame):
    with (root / 'stopped').open('a') as log: log.write(name + '\n')
    sys.exit(0)
signal.signal(signal.SIGINT, done)
signal.signal(signal.SIGTERM, done)
(root / (name + '.pid')).write_text(str(os.getpid()))
while True: time.sleep(0.02)
