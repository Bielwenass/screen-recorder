# Screen Recorder

A minimal screen recorder for GNOME on Wayland. It records the screen (or one window), your microphone and the system audio into a single MP4.

Open it from the app grid or with a keyboard shortcut, and start and stop recordings from a small window. It also works from the command line, as `screenrec`.

It's one Python script on top of GStreamer and the desktop's screen-sharing portal, for Debian 12 or later with GNOME.

## Install

Put this folder where you want to keep it, then run this from a terminal on the desktop:

```sh
./install.sh
```

It sets everything up for the current user:

- Installs any missing packages with `sudo apt-get`. A stock GNOME desktop normally lacks only `ffmpeg` and `pulseaudio-utils`.
- Adds Screen Recorder to the app grid.
- Adds a <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>R</kbd> keyboard shortcut. If you already have one for screenrec, its key and options are kept.
- Links `screenrec` into `~/.local/bin`, so you can also run it from any terminal.

It runs from this folder rather than copying itself elsewhere, so updating the folder is enough to update it. If you move the folder, run `./install.sh` again.

## Recording

1. Open **Screen Recorder** from the app grid, or press <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>R</kbd>.
2. Choose whether to record the microphone and the system audio, and pick a resolution and frame rate. Your choices are remembered.
3. Click **Start Recording**. The first time, GNOME asks which screen or window to share. Later recordings reuse that choice and start right away. Click **Change** first to be asked again.
4. To stop, press the shortcut again, click **Stop Recording**, or stop the screen share from GNOME's top bar.

Recordings go to `~/Videos/Screencasts/screenrec-<date>_<time>.mp4`. A message shows when one is saved, and the folder button opens them in Files, with the last one selected.

- When recording the whole screen, the window minimizes itself first, so it isn't in the video. When recording a single window, it stays open and shows a timer.
- Closing the window during a recording stops it and saves the file first.
- Audio comes from whatever input and output are active in GNOME Settings → Sound when the recording starts. The window shows which devices those are. The mic and system audio are mixed into one track.

### Keyboard shortcut

One shortcut does both: it opens the window, or stops the recording if one is running, so the window doesn't end up in the last seconds of the video.

To change the key, go to Settings → Keyboard → View and Customize Shortcuts → Custom Shortcuts. If you'd rather start recording right away, without the window, remove `--gui` from its command.

## Command line

```sh
screenrec            # start recording
screenrec            # run it again to stop (or press Ctrl+C)
screenrec --gui      # open the window
```

Without `--gui`, it records with the options below rather than the window's settings, but reuses the same remembered screen or window. It prints which audio devices it's recording, and a notification shows when the recording is saved. Running it also stops a recording started from the window.

Pressing Ctrl+C a second time quits right away, without waiting for the file to be finished cleanly. The `.mkv` it leaves is still playable.

| Option | |
|---|---|
| `-o FILE` | Output file, `.mp4` or `.mkv` |
| `--fps N` | Frame rate (default 30) |
| `--height N` | Scale down to N pixels tall, e.g. `--height 720` for 720p (never scales up) |
| `--no-mic` | Don't record the microphone |
| `--no-system-audio` | Don't record what the computer plays |
| `--pick` | Forget the remembered screen/window and ask again |
| `--gui` | Open the window instead. If a recording is running, stop it. The options above don't apply to it |
| `--install` | Add Screen Recorder to the app grid, and nothing else (`install.sh` does this too) |

## Uninstall

```sh
./uninstall.sh
```

This removes the app-grid entry (and its pin on the dash), the keyboard shortcut, the `screenrec` link, the saved settings, and the permission GNOME remembers for recording your screen or window. It keeps your recordings, this folder and the installed packages, which other software may be using.

## How it works

- **Video:** the xdg-desktop-portal ScreenCast API hands over a PipeWire stream. The video is encoded with x264 (CRF-style quality 23, `veryfast`) and locked to the first frame's size. A window resized mid-recording gets letterboxed.
- **Clock:** the pipeline runs on the system clock. `pipewiresrc`'s own clock runs fast for video streams, which made timestamps race ahead of real time.
- **Audio:** at startup, `pactl` looks up the default source (the mic) and the default sink. `pulsesrc` records the mic and the sink's `.monitor`, mixes them and encodes to AAC at 192 kbps. It avoids the `@DEFAULT_MONITOR@` alias because PipeWire can resolve that to the microphone.
- **Files:** it records to Matroska, which stays playable if the recorder crashes. When the recording stops, ffmpeg remuxes it to MP4 without re-encoding. If the remux fails, the `.mkv` is kept.
- **Window:** GTK 4 and libadwaita, which are only loaded for `--gui`, so the command line still starts quickly. Its settings are in `~/.local/state/screenrec/settings.json`. Only one window runs at a time: opening it again brings the existing one to the front. While recording, it holds the same PID file as the command-line recorder, which is how running `screenrec` (or the shortcut) can stop it.

## Smaller files for archiving

Recordings are H.264 + AAC, which is cheap to encode live and plays everywhere. To keep recordings long-term, re-encode them to AV1 + Opus. That's slow, but files typically come out 30–50% smaller at similar quality:

```sh
ffmpeg -i in.mp4 -c:v libsvtav1 -preset 6 -crf 35 -c:a libopus -b:a 96k out.mkv
```

Raise `-crf` for smaller files and lower it for better quality. A higher `-preset` encodes faster but compresses less.
