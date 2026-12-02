"""Measure the real render path and run integration checks without user data."""
import json
import pathlib
import subprocess
import tempfile

from compare_resources import file_digest, measured


def main():
    project = pathlib.Path(__file__).resolve().parent.parent
    tool = project / ".build/runtime-probe"
    tool.parent.mkdir(exist_ok=True)
    subprocess.run(["swiftc", "-O", "-whole-module-optimization", "-swift-version", "5", "-D", "RESOURCE_BENCHMARK"] +
                   [str(project / "Sources" / name) for name in ("Audio.swift", "MusicStyles.swift", "ProceduralSynth.swift", "Workspace.swift", "Video.swift", "Presets.swift")] +
                   [str(project / "Tools/RuntimeProbe.swift"), "-o", str(tool)], check=True)
    cases = []
    digests = []
    with tempfile.TemporaryDirectory(prefix="bgm-runtime-") as directory:
        root = pathlib.Path(directory)
        for iteration, mode in [(run, mode) for run in range(1, 4) for mode in ("whole", "stream")] + [
                (1, "retained"), (1, "rolling"), (1, "edge"), (1, "soak")]:
            folder = root / f"{mode}-{iteration}"
            folder.mkdir()
            output, counters = measured([str(tool), mode, str(folder)])
            result = json.loads(output)
            result.update(counters, iteration=iteration)
            if mode in ("whole", "stream"):
                digests.append(file_digest(folder / "render.wav"))
                result["wav_sha256"] = digests[-1]
                (folder / "render.wav").unlink()
            cases.append(result)
            print(json.dumps(result), flush=True)
        assert len(set(digests)) == 1, "Output bytes differ"
    (project / ".build/runtime-verification.json").write_text(json.dumps(cases, indent=2) + "\n")


if __name__ == "__main__":
    main()
