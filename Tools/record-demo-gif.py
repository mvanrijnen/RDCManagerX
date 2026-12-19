"""Record the README demo of dynamic resolution as an animated GIF.

Open RDCManagerX with a demo file (fake names only: the GIF goes into the public repo), connect one session to a
test machine with a few windows open, make the session fill the window (no maximized window) and leave the PC
alone while this runs. The script finds the RDCManagerX window, keeps it on top, resizes it in steps (pausing so
the remote desktop can follow) and captures the screen area of the window. Afterwards the window gets its old
size back.

    python Tools\\record-demo-gif.py [--out Docs\\images\\dynamic-resolution.gif] [--width 960] [--preview DIR]

Needs Pillow. Only resizes and captures; it sends no keys or mouse input.
"""

import argparse
import ctypes
import ctypes.wintypes as wt
import os
import time

from PIL import Image, ImageGrab

user32 = ctypes.windll.user32
kernel32 = ctypes.windll.kernel32
dwmapi = ctypes.windll.dwmapi

HWND_TOPMOST = -1
HWND_NOTOPMOST = -2
SWP_NOMOVE = 0x0002
SWP_NOZORDER = 0x0004
SWP_NOACTIVATE = 0x0010
SW_RESTORE = 9
DWMWA_EXTENDED_FRAME_BOUNDS = 9
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000

FPS = 10
BACKGROUND = (230, 230, 230)
# Width and height as a fraction of the starting size; the window moves through these and back.
STEPS = [(1.0, 1.0), (0.72, 0.85), (0.52, 0.70), (0.80, 0.62), (1.0, 1.0)]
MOVE_SECONDS = 0.8
HOLD_SECONDS = 2.2


def process_name(hwnd):
    pid = wt.DWORD()
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid.value)
    if not handle:
        return ''
    try:
        buf = ctypes.create_unicode_buffer(1024)
        size = wt.DWORD(len(buf))
        if kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            return os.path.basename(buf.value).lower()
        return ''
    finally:
        kernel32.CloseHandle(handle)


def window_rect(hwnd):
    rect = wt.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    return rect.left, rect.top, rect.right, rect.bottom


def visible_rect(hwnd):
    """The window without its invisible resize border and shadow."""
    rect = wt.RECT()
    if dwmapi.DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, ctypes.byref(rect), ctypes.sizeof(rect)) == 0:
        return rect.left, rect.top, rect.right, rect.bottom
    return window_rect(hwnd)


def find_main_window():
    found = []

    @ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    def callback(hwnd, _):
        if user32.IsWindowVisible(hwnd) and user32.GetWindowTextLengthW(hwnd) > 0 and process_name(hwnd) == 'rdcmanagerx.exe':
            left, top, right, bottom = window_rect(hwnd)
            found.append(((right - left) * (bottom - top), hwnd))
        return True

    user32.EnumWindows(callback, 0)
    if not found:
        raise SystemExit('No RDCManagerX window found.')
    return max(found)[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out', default=os.path.join('Docs', 'images', 'dynamic-resolution.gif'))
    parser.add_argument('--width', type=int, default=960, help='width of the GIF in pixels')
    parser.add_argument('--preview', help='folder for a few PNG frames to check before committing')
    args = parser.parse_args()

    user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))  # per monitor v2: physical pixels
    hwnd = find_main_window()
    if user32.IsZoomed(hwnd):
        user32.ShowWindow(hwnd, SW_RESTORE)
        time.sleep(1.0)

    start_window = window_rect(hwnd)
    start_w = start_window[2] - start_window[0]
    start_h = start_window[3] - start_window[1]
    canvas_box = visible_rect(hwnd)
    canvas_size = (canvas_box[2] - canvas_box[0], canvas_box[3] - canvas_box[1])

    frames = []

    def grab():
        box = visible_rect(hwnd)
        shot = ImageGrab.grab(bbox=box, all_screens=True)
        frame = Image.new('RGB', canvas_size, BACKGROUND)
        frame.paste(shot, (box[0] - canvas_box[0], box[1] - canvas_box[1]))
        frames.append(frame)

    def resize(fw, fh):
        user32.SetWindowPos(hwnd, 0, 0, 0, round(start_w * fw), round(start_h * fh), SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE)

    user32.SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | 0x0001 | SWP_NOACTIVATE)
    try:
        time.sleep(0.5)
        current = STEPS[0]
        for _ in range(int(HOLD_SECONDS * FPS / 2)):
            grab()
            time.sleep(1 / FPS)
        for target in STEPS[1:]:
            moves = int(MOVE_SECONDS * FPS)
            for i in range(1, moves + 1):
                t = i / moves
                resize(current[0] + (target[0] - current[0]) * t, current[1] + (target[1] - current[1]) * t)
                time.sleep(1 / FPS)
                grab()
            current = target
            for _ in range(int(HOLD_SECONDS * FPS)):
                time.sleep(1 / FPS)
                grab()
    finally:
        user32.SetWindowPos(hwnd, 0, start_window[0], start_window[1], start_w, start_h, SWP_NOZORDER | SWP_NOACTIVATE)
        user32.SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | 0x0001 | SWP_NOACTIVATE)

    scale = min(1.0, args.width / canvas_size[0])
    size = (round(canvas_size[0] * scale), round(canvas_size[1] * scale))
    out_frames = [f.resize(size, Image.LANCZOS).quantize(colors=128, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE) for f in frames]
    out_frames[0].save(args.out, save_all=True, append_images=out_frames[1:], duration=int(1000 / FPS), loop=0, optimize=True, disposal=1)

    if args.preview:
        os.makedirs(args.preview, exist_ok=True)
        for i in range(0, len(frames), max(1, len(frames) // 8)):
            frames[i].resize(size, Image.LANCZOS).save(os.path.join(args.preview, 'frame-%03d.png' % i))

    print('%d frames, %dx%d, %.1f MB -> %s' % (len(frames), size[0], size[1], os.path.getsize(args.out) / 1048576, args.out))


if __name__ == '__main__':
    main()
