#!/usr/bin/env bash
# Set up screenrec for the current user on Debian (12 or later) with GNOME.
# Safe to run again, e.g. after updating or moving this folder.
set -euo pipefail

packages=(
    # The recorder itself
    python3-gi gir1.2-gstreamer-1.0
    gstreamer1.0-plugins-base
    gstreamer1.0-plugins-good  # pulsesrc, matroskamux
    gstreamer1.0-plugins-bad   # voaacenc, h264parse
    gstreamer1.0-plugins-ugly  # x264enc
    gstreamer1.0-pipewire      # pipewiresrc
    xdg-desktop-portal-gnome
    # Not part of a stock GNOME desktop: pactl, to find the mic and output, and
    # ffmpeg, to turn the recording into an MP4
    pulseaudio-utils ffmpeg
    # The window (--gui)
    gir1.2-gtk-4.0 gir1.2-adw-1
    # gsettings, for the keyboard shortcut below
    libglib2.0-bin
)
shortcut='<Super><Alt>r'

media_keys=org.gnome.settings-daemon.plugins.media-keys
keys_path=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings

die() { echo "install.sh: $*" >&2; exit 1; }
warn() { echo "Note: $*" >&2; }

script=$(dirname "$(readlink -f "$0")")/screenrec

[[ $EUID -ne 0 ]] || die "run this as your own user, not root. It asks for sudo if it needs to install packages."
command -v apt-get >/dev/null || die "this needs Debian (no apt-get found)."
[[ -x $script ]] || die "$script is missing or not executable."
[[ $script != *[\'\"\\\$\`%]* ]] || die "move this folder somewhere without quotes, \\, \$, \` or % in its path."

# Packages
missing=()
for package in "${packages[@]}"; do
    status=$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) || true
    [[ $status == installed ]] || missing+=("$package")
done
if ((${#missing[@]})); then
    echo "Installing: ${missing[*]}"
    if ! command -v sudo >/dev/null; then
        die "sudo isn't available. As root, run this and then try again:
  apt-get install ${missing[*]}"
    fi
    sudo apt-get update
    sudo apt-get install "${missing[@]}"
fi

# App grid
"$script" --install

# PATH
link=$HOME/.local/bin/screenrec
if [[ -e $link ]] && { [[ ! -L $link ]] || ! grep -qs local.screenrec "$link"; }; then
    warn "left $link alone, since it isn't a link to this screenrec."
else
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$script" "$link"
    echo "Linked $link"
    case :$PATH: in
        *:"$HOME/.local/bin":*) ;;
        *) warn "$HOME/.local/bin isn't on your PATH yet. Log out and back in to run plain 'screenrec'." ;;
    esac
fi

# Keyboard shortcut. An existing screenrec shortcut keeps its key and options, and
# only has its path updated.
get() { gsettings get "$media_keys.custom-keybinding:$1" "$2" | sed "s/^['\"]//; s/['\"]\$//"; }
put() { gsettings set "$media_keys.custom-keybinding:$1" "$2" "'$3'"; }

add_shortcut() {
    local list path command rest taken=
    local ours="^\"?/[^\"']*/screenrec\"?( [^\"']*)?\$"  # a plain call to a screenrec
    list=$(gsettings get "$media_keys" custom-keybindings)
    for path in $(grep -o "/[^']*/" <<<"$list" || true); do
        command=$(get "$path" command)
        if [[ $command =~ $ours ]]; then
            rest=${command##*/screenrec}
            put "$path" command "\"$script\"${rest#\"}"
            echo "Keyboard shortcut: $(get "$path" binding)"
            return
        fi
        [[ $(get "$path" binding) != "$shortcut" ]] || taken=$(get "$path" name)
    done
    if [[ $taken ]]; then
        warn "didn't add a keyboard shortcut: $shortcut is already used by \"$taken\"."
        return
    fi
    path=$keys_path/screenrec/
    put "$path" name "Screen Recorder"
    put "$path" command "\"$script\" --gui"
    put "$path" binding "$shortcut"
    if [[ $list == *"'"* ]]; then
        list="${list%]}, '$path']"
    else
        list="['$path']"
    fi
    gsettings set "$media_keys" custom-keybindings "$list"
    echo "Keyboard shortcut: $shortcut"
}

# Without a session bus (e.g. from cron), gsettings can't save anything.
if ! gsettings list-schemas | grep -x "$media_keys" >/dev/null; then
    warn "didn't add a keyboard shortcut, since this doesn't look like a GNOME desktop."
elif [[ ! ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
    warn "didn't add a keyboard shortcut. Run this again from a terminal on the desktop."
else
    add_shortcut
fi

if [[ ${XDG_SESSION_TYPE:-} != wayland || ${XDG_CURRENT_DESKTOP:-} != *GNOME* ]]; then
    warn "this isn't a GNOME on Wayland session, which is what screenrec is made for."
fi
echo "Done. Open Screen Recorder from the app grid, or run: screenrec --gui"
