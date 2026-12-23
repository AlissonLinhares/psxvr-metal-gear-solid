"""Where the body scripts read and write (see README.md)."""
import os
REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../..")) + "/"
OUT = os.path.abspath(os.environ.get("VR_BODY_BUILD", REPO + "assets/vr_models/build/body")) + "/"
MAKEHUMAN = os.environ.get("MAKEHUMAN_DATA", "") + "/"
os.makedirs(OUT + "game", exist_ok=True)
