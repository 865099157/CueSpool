"""Compare three storage strategies in fresh processes."""
import hashlib
import json
import pathlib
import re
import subprocess
import tempfile


def file_digest(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(262144), b""):
            digest.update(chunk)
    return digest.hexdigest()


def measured(command):
    result = subprocess.run(["/usr/bin/time", "-l"] + command, capture_output=True, text=True, check=True)
    counters = {
        "peak_rss": int(re.search(r"(\d+)\s+maximum resident set size", result.stderr)[1]),
        "peak_footprint": int(re.search(r"(\d+)\s+peak memory footprint", result.stderr)[1]),
    }
    return result.stdout, counters


def main():
    project = pathlib.Path(__file__).resolve().parent.parent
    evidence = []
    with tempfile.TemporaryDirectory(prefix="bgm-compare-") as folder:
        root = pathlib.Path(folder)
        probe = str(root / "resource-probe")
        subprocess.run(["swiftc", "-O", str(project / "Tools/ResourceProbe.swift"), "-o", probe], check=True)
        for iteration in range(1, 4):
            digests = []
            for mode in ("all", "stream", "compress"):
                target = root / (mode + ".raw")
                output, counters = measured([probe, mode, str(target)])
                sample = json.loads(output)
                sample.update(counters, allocated_bytes=target.stat().st_blocks * 512, iteration=iteration)
                evidence.append(sample)
                if mode != "compress":
                    digests.append(file_digest(target))
                target.unlink()
            assert len(set(digests)) == 1
    output = project / ".build/resource-strategy-benchmark.json"
    output.write_text(json.dumps(evidence, indent=2) + "\n")
    for row in evidence:
        print(row["mode"], row["iteration"], *(round(row[k] / 2**20, 1) for k in
              ("peak_rss", "final_rss", "allocated_bytes")), round(row["seconds"], 3))


if __name__ == "__main__":
    main()
