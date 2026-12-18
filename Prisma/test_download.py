"""Local, end-to-end tests using a real HTML player, yt-dlp and FFmpeg."""
import functools
import http.server
import signal
import subprocess
import sys
import tempfile
import threading
from pathlib import Path


class Handler(http.server.SimpleHTTPRequestHandler):
    started = threading.Event()
    release = threading.Event()

    def do_GET(self):
        if self.path == "/slow.mp4":
            self.started.set()
            self.release.wait(timeout=20)
            return
        super().do_GET()


def run(url, fmt, destination, success=True, expected=(), absent=()):
    p = subprocess.run(["build/Test/MacOS/DownloadCheck", url, fmt, destination],
                       capture_output=True, text=True, timeout=45)
    assert not list(destination.glob(".prisma-*")), "Archivos temporales sin borrar"
    if not success:
        assert p.returncode == 1, (p.stdout, p.stderr)
        return
    assert p.returncode == 0, (p.stdout, p.stderr)
    for phrase in expected:
        assert phrase in p.stdout, p.stdout
    for phrase in absent:
        assert phrase not in p.stdout, p.stdout
    result = Path(p.stdout.splitlines()[-1])
    assert result.is_file() and result.parent.samefile(destination)
    print(p.stdout, flush=True)
    return result


def audio_fixtures(root):
    for name, flags in [
        ("music.mp3", ["-c:a", "libmp3lame", "-b:a", "320k"]),
        ("variable.webm", ["-c:a", "libopus", "-vbr", "on", "-b:a", "96k"]),
        ("lossless.wav", ["-c:a", "pcm_s16le"]),
    ]:
        subprocess.run(["build/Test/Helpers/ffmpeg", "-v", "error", "-f", "lavfi",
                        "-i", "sine=frequency=440:sample_rate=44100:duration=3",
                        "-ac", "2", *flags, root / name], check=True)


def check_quality(base, folder):
    wav = run(base + "/music.mp3", "WAV 24", folder, expected=(
        "Origen · MP3 · 320 kb/s de media", "44,1 kHz · Estéreo · Con pérdida",
        "Salida · WAV de 24 bits", "no recupera el detalle perdido"))
    assert wav.suffix == ".wav"
    run(base + "/music.mp3", "Original", folder,
        expected=("Origen · MP3 · 320 kb/s de media", "Salida · Original"), absent=("no recupera",))
    run(base + "/lossless.wav", "FLAC", folder,
        expected=("Origen · PCM 16 bits · 1411 kb/s de media", "Salida · FLAC"),
        absent=("Con pérdida", "no recupera"))
    run(base + "/variable.webm", "WAV 16", folder,
        expected=("Origen · Opus · ", "kb/s de media", "48 kHz", "Salida · WAV de 16 bits"))


def check(base, source, folder):
    check_quality(base, folder)
    page = base + "/player.html"
    original = run(base + "/sample.mp4", "Original", folder)
    assert original.read_bytes() == source.read_bytes()
    wav24 = run(page, "WAV 24", folder, expected=("Origen · AAC · ", "kb/s de media", "Con pérdida"))
    wav16 = run(page, "WAV 16", folder)
    assert wav16 != wav24 and wav16.stem.endswith(" (1)")
    for path, codec in [(wav24, "pcm_s24le"), (wav16, "pcm_s16le"),
                        (run(page, "FLAC", folder), "flac"),
                        (run(page, "MP3", folder), "mp3"),
                        (run(page, "MP4", folder), "h264")]:
        ff = subprocess.run(["build/Test/Helpers/ffmpeg", "-hide_banner", "-xerror",
                             "-i", path, "-f", "null", "-"],
                            capture_output=True, text=True, check=True)
        tracks = ff.stderr.split("Stream mapping:")[0]
        assert codec in tracks and "Audio:" in tracks, tracks
        assert ("Video:" in tracks) == (codec == "h264"), tracks
    files = set(folder.iterdir())
    for invalid in ["file:///etc/passwd", "http://example.org/video", base + "/missing.mp4"]:
        run(invalid, "FLAC", folder, success=False)
    with subprocess.Popen(["build/Test/MacOS/DownloadCheck", base + "/slow.mp4",
                           "WAV 24", folder]) as job:
        try:
            assert Handler.started.wait(timeout=15), "No se inició la descarga"
            job.send_signal(signal.SIGINT)
            assert job.wait(timeout=6) == 130
        finally:
            Handler.release.set()
    assert set(folder.iterdir()) == files
    assert original.read_bytes() == source.read_bytes()
    print("Descargas, formatos, colisiones y errores verificados.")


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    source = Path(sys.argv[1])
    (root / "sample.mp4").write_bytes(source.read_bytes())
    (root / "player.html").write_text(
        '<html><title>Prisma de prueba</title><video controls>'
        '<source src="/sample.mp4" type="video/mp4"></video></html>')
    audio_fixtures(root)
    output = root / "Mis descargas"
    output.mkdir()
    handler = functools.partial(Handler, directory=directory)
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            check("http://127.0.0.1:%d" % server.server_port, source, output)
        finally:
            server.shutdown()
