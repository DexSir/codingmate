"""Puts workshop/thumbnail.gif on the Workshop item, as the Steam user who is signed in. GMod's
own gmpublish.exe only takes JPEGs, so this asks Steam directly, through the Steam library that
comes with the game. It changes the thumbnail and nothing else: not the addon, the text or who
can see it. Steam must be running.

  python scripts/set-workshop-preview.py [--check]    --check only shows the item, as it is now
"""
import ctypes as c
import os
import sys
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
GMOD = 4000
GAME = Path(os.environ.get("CODINGMATE_GMOD_DIR") or r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod")
VISIBILITY = {0: "public", 1: "friends only", 2: "hidden", 3: "unlisted"}


class Submitted(c.Structure):  # SubmitItemUpdateResult_t
    ID = 3404
    _fields_ = [("result", c.c_int), ("needs_agreement", c.c_bool), ("item", c.c_uint64)]


class Queried(c.Structure):  # SteamUGCQueryCompleted_t
    ID = 3401
    _fields_ = [("query", c.c_uint64), ("result", c.c_int), ("returned", c.c_uint32), ("total", c.c_uint32),
                ("cached", c.c_bool), ("cursor", c.c_char * 256)]


class Details(c.Structure):  # the start of SteamUGCDetails_t, and room for the rest
    _fields_ = [("item", c.c_uint64), ("result", c.c_int), ("type", c.c_int), ("creator", c.c_uint32), ("consumer", c.c_uint32),
                ("title", c.c_char * 129), ("description", c.c_char * 8000), ("owner", c.c_uint64), ("created", c.c_uint32),
                ("updated", c.c_uint32), ("added", c.c_uint32), ("visibility", c.c_int), ("rest", c.c_char * 8192)]


class Steam:
    def __init__(self):
        os.environ["SteamAppId"] = os.environ["SteamGameId"] = str(GMOD)
        dll = GAME.parent / "bin/win64/steam_api64.dll"
        if not dll.exists():
            sys.exit(f"Can't find {dll}. Set CODINGMATE_GMOD_DIR to the game's garrysmod folder.")
        self.api = c.CDLL(str(dll))
        why = c.create_string_buffer(1024)
        if self.api.SteamAPI_InitFlat(why) != 0:
            sys.exit(f"Steam didn't answer: {why.value.decode(errors='replace')}")
        self.ugc, self.utils = self.get("SteamAPI_SteamUGC_v021"), self.get("SteamAPI_SteamUtils_v010")

    def get(self, name):
        f = self.api[name]
        f.restype = c.c_void_p
        return c.c_void_p(f())

    def call(self, name, *args, returns=c.c_uint64):
        f = self.api[f"SteamAPI_ISteamUGC_{name}"]
        f.restype = returns
        return f(self.ugc, *args)

    def wait(self, call, kind):
        call, failed, answer = c.c_uint64(call), c.c_bool(), kind()
        for _ in range(600):
            self.api.SteamAPI_RunCallbacks()
            if self.api.SteamAPI_ISteamUtils_IsAPICallCompleted(self.utils, call, c.byref(failed)) & 0xFF:
                break
            time.sleep(0.2)
        else:
            sys.exit("Steam didn't answer within two minutes.")
        ok = self.api.SteamAPI_ISteamUtils_GetAPICallResult(self.utils, call, c.byref(answer), c.sizeof(answer), kind.ID, c.byref(failed)) & 0xFF
        if not ok or failed.value or answer.result != 1:  # 1: k_EResultOK
            sys.exit(f"Steam refused: result {answer.result}.")
        return answer

    def show(self, item):
        query = c.c_uint64(self.call("CreateQueryUGCDetailsRequest", (c.c_uint64 * 1)(item), c.c_uint32(1)))
        self.call("SetReturnLongDescription", query, c.c_bool(True), returns=c.c_bool)
        self.wait(self.call("SendQueryUGCRequest", query), Queried)
        details, url = Details(), c.create_string_buffer(1024)
        self.call("GetQueryUGCResult", query, c.c_uint32(0), c.byref(details), returns=c.c_bool)
        self.call("GetQueryUGCPreviewURL", query, c.c_uint32(0), url, c.c_uint32(1024), returns=c.c_bool)
        self.call("ReleaseQueryUGCRequest", query, returns=c.c_bool)
        if details.result != 1:
            sys.exit(f"Steam can't show item {item}: result {details.result}.")
        print(f"{details.title.decode()}: {VISIBILITY.get(details.visibility, details.visibility)}, "
              f"{len(details.description.decode(errors='replace'))} characters of text, thumbnail {url.value.decode()}")

    def set_preview(self, item, picture):
        update = c.c_uint64(self.call("StartItemUpdate", c.c_uint32(GMOD), c.c_uint64(item)))
        if not self.call("SetItemPreview", update, str(picture).encode(), returns=c.c_bool):
            sys.exit("Steam didn't take the picture.")
        done = self.wait(self.call("SubmitItemUpdate", update, None), Submitted)
        if done.needs_agreement:
            print("Steam wants you to accept the Workshop agreement first: open the item's page.")


if __name__ == "__main__":
    item = int((root / "workshop/workshop-id.txt").read_text().strip())
    gif = root / "workshop/thumbnail.gif"
    if gif.stat().st_size >= 1024 * 1024:
        sys.exit("The thumbnail is over 1 MB; Steam won't take it.")
    steam = Steam()
    try:
        steam.show(item)
        if "--check" not in sys.argv:
            steam.set_preview(item, gif)
            steam.show(item)
    finally:
        steam.api.SteamAPI_Shutdown()
