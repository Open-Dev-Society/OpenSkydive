# dmgbuild settings. Icons stay visible in the default Finder icon view.
from pathlib import Path

payload = Path(defines["payload"])
background = str(payload / "Finder Background.png")
icon = str(payload / "Volume.icns")
files = [str(payload / name) for name in ("Install OpenSkydive.pkg", "Listen to the Demo.wav")]
# dmgbuild's default volume size can undercount a multi-gigabyte flat package.
size = f"{(sum(Path(file).stat().st_size for file in files) + (1 << 20) - 1) // (1 << 20) + 192}m"
icon_locations = {"Install OpenSkydive.pkg": (120, 299), "Listen to the Demo.wav": (312, 299)}
window_rect = ((160, 130), (720, 416))
icon_size = 68
text_size = 13
hide_extensions = ["Install OpenSkydive.pkg", "Listen to the Demo.wav"]
show_toolbar = False
show_sidebar = False
show_status_bar = False
show_pathbar = False
default_view = "icon-view"
# Installer already compresses its payload. Avoid a second compression pass.
format = "UDRO"
