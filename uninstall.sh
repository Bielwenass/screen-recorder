#!/usr/bin/env bash
# Undo install.sh for the current user. Keeps recordings, this folder, and the
# packages install.sh added, since other software may be using those by now.
set -euo pipefail

media_keys=org.gnome.settings-daemon.plugins.media-keys
app=local.screenrec

die() { echo "uninstall.sh: $*" >&2; exit 1; }
warn() { echo "Note: $*" >&2; }

[[ $EUID -ne 0 ]] || die "run this as your own user, not root."

# Shortcuts and permissions are stored through the session bus, so without one this
# could only do half the job.
[[ ${DBUS_SESSION_BUS_ADDRESS:-} ]] || die "run this from a terminal on the desktop."

# Don't pull the rug out from under a recording or an open window.
call() { gdbus call --session --dest "$1" --object-path "$2" --method "$3" "${@:4}"; }
running=$(call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner "$app") \
    || die "couldn't reach the session bus."
pid=$(cat "${XDG_RUNTIME_DIR:-/tmp}/screenrec.pid" 2>/dev/null) || pid=
if [[ $running == "(true,)" ]] || { [[ $pid ]] && grep -qs screenrec "/proc/$pid/cmdline"; }; then
    die "Screen Recorder is running. Stop the recording, close the window and try again."
fi

removed=0
remove() {
    local file
    for file; do
        [[ -e $file || -L $file ]] || continue
        rm -- "$file"
        echo "Removed $file"
        removed=1
    done
}

# drop LIST ITEM: a gsettings list of strings without one of its items
drop() {
    local items
    items=$(grep -o "'[^']*'" <<<"$1" | grep -vxF "'$2'" | paste -sd,) || true
    echo "[$items]"
}

has_schema() { gsettings list-schemas | grep -x "$1" >/dev/null; }

# Keyboard shortcut: any that runs a screenrec, whichever folder it was in.
if has_schema "$media_keys"; then
    ours="^\"?/[^\"']*/screenrec\"?( [^\"']*)?\$"  # as in install.sh
    list=$(gsettings get "$media_keys" custom-keybindings)
    for path in $(grep -o "/[^']*/" <<<"$list" || true); do
        key=$media_keys.custom-keybinding:$path
        command=$(gsettings get "$key" command | sed "s/^['\"]//; s/['\"]\$//")
        [[ $command =~ $ours ]] || continue
        echo "Removed the keyboard shortcut $(gsettings get "$key" binding)"
        list=$(drop "$list" "$path")
        gsettings set "$media_keys" custom-keybindings "$list"
        for name in name command binding; do
            gsettings reset "$key" "$name"
        done
        removed=1
    done
fi

# Pinned to the dash
if has_schema org.gnome.shell; then
    favorites=$(gsettings get org.gnome.shell favorite-apps)
    if [[ $favorites == *"'$app.desktop'"* ]]; then
        gsettings set org.gnome.shell favorite-apps "$(drop "$favorites" "$app.desktop")"
        echo "Unpinned it from the dash"
        removed=1
    fi
fi

# App grid
data=${XDG_DATA_HOME:-$HOME/.local/share}
remove "$data/applications/$app.desktop" "$data/icons/hicolor/scalable/apps/$app.svg"

# PATH: only a link to a screenrec, or one left dangling after the folder moved.
link=$HOME/.local/bin/screenrec
if [[ -L $link && $(readlink "$link") == */screenrec ]] && { [[ ! -e $link ]] || grep -qs "$app" "$link"; }; then
    remove "$link"
elif [[ -e $link || -L $link ]]; then
    warn "left $link alone, since it isn't a link to this screenrec."
fi

# The remembered screen or window. GNOME keeps the permission to record it in its
# own store, under the token, so deleting only our file would leave that behind.
state=${XDG_STATE_HOME:-$HOME/.local/state}/screenrec
token=$(cat "$state/restore-token" 2>/dev/null) || token=
if [[ $token ]]; then
    store=org.freedesktop.impl.portal.PermissionStore
    if result=$(call "$store" "/${store//.//}" "$store.Delete" screencast "$token" 2>&1); then
        echo "Revoked the permission to record the remembered screen or window"
        removed=1
    elif [[ $result != *NotFound* ]]; then
        # Keep the token, so that running this again can retry.
        die "couldn't revoke the permission to record the remembered screen or window: $result"
    fi
fi
remove "$state/restore-token" "$state/settings.json"
if [[ -d $state ]]; then
    rmdir --ignore-fail-on-non-empty "$state"
fi

if ((removed)); then
    echo "Done. Your recordings, this folder and the installed packages were kept."
else
    echo "Nothing to remove."
fi
