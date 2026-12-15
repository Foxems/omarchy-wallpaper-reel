"""Exercise Omarchy's real git lifecycle in a disposable home with stubbed shell IPC."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

repo = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as d:
    home = Path(d)
    source = home/"fixture"
    shutil.copytree(repo, source, ignore=shutil.ignore_patterns(".git","__pycache__"))
    env = dict(os.environ, HOME=d, XDG_RUNTIME_DIR=d, XDG_CONFIG_HOME=d,
               PATH=d+":"+os.environ["PATH"], GIT_CONFIG_NOSYSTEM="1")
    ipc = home/"omarchy-shell"
    ipc.write_text("""#!/bin/sh
case "$2" in
  listPlugins) omarchy-plugin-catalog ;;
  enablePlugin) echo ok ;;
  rescanPlugins|reloadPlugins) exit 0 ;;
  *) exit 1 ;;
esac
""")
    ipc.chmod(0o700)
    def run(*args):
        subprocess.run(args,env=env,cwd=source,check=True,timeout=12)
    def snapshot():
        run("git","add",".")
        run("git","-c","user.name=Fixture","-c","user.email=test@example.invalid","commit","-qm","fixture")
    run("git","init","-q")
    snapshot()
    uid = "foxems.wallpaper-reel"
    destination = home/".config/omarchy/plugins"/uid
    run("omarchy-plugin-add",source,"--enable","--yes")
    assert (destination/"Reel.qml").exists()
    (source/"upgrade").touch()
    snapshot()
    run("omarchy-plugin-update",uid,"--yes")
    assert (destination/"upgrade").exists()
    run("omarchy-plugin-remove",uid,"--yes")
    assert not destination.exists()
