"""Stream 48 kHz mono PCM from one Caramel-2 engine over a private pipe."""

import json
from pathlib import Path
import struct
import sys


def main():
    root = Path(sys.argv[1]).resolve()
    sys.path.insert(0, str(root))
    from caramel import CaramelEngine

    output = sys.stdout.buffer
    engine = CaramelEngine(root / "weights")
    # Compile the streaming path as soon as the app starts the worker.
    # The warm-up samples stay in this process.
    next(engine.stream("Ready."), None)

    for line in sys.stdin:
        request = json.loads(line)
        for text in request["phrases"]:
            for audio in engine.stream(text, voice=request["voice"]):
                samples = audio.astype("<f4", copy=False).tobytes()
                if samples:
                    output.write(struct.pack("<I", len(samples)))
                    output.write(samples)
                    output.flush()
        output.write(struct.pack("<I", 0))
        output.flush()


if __name__ == "__main__":
    main()
