#!/bin/sh
set -eu

case "$1" in
    prepare)
        stage=$2
        version=$3
        # The installed app verified the signature over the version and archive.
        mkdir "$stage/source"
        /usr/bin/tar -xzf "$stage/source.tar.gz" -C "$stage/source"
        # Build in the background: a trap only runs once the shell is waiting,
        # and the app's timeout has to stop the build, not just this script.
        /usr/bin/make -C "$stage/source" app &
        build=$!
        trap 'kill "$build" 2>/dev/null' TERM
        wait "$build"
        trap - TERM
        app="$stage/source/build/Vyvanse.app"
        test -x "$app/Contents/MacOS/Vyvanse"
        test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")" = "$version"
        /usr/bin/codesign --verify --strict "$app"
        ;;
    install)
        pid=$2
        app=$3
        stage=$4
        id=${stage##*/vyvanse-update-}
        while kill -0 "$pid" 2>/dev/null; do sleep 1; done
        trap 'rm -rf "$stage"' EXIT
        reopen() {
            /usr/bin/open "$app" --args --vyvanse-rollback || true
            exit 1
        }
        # Stage on the destination volume so both final moves are renames.
        work=$(mktemp -d "${app%/*}/.vyvanse-update.XXXXXX") || reopen
        if ! /usr/bin/ditto "$stage/source/build/Vyvanse.app" "$work/new.app" ||
           ! /usr/bin/codesign --verify --strict "$work/new.app" ||
           ! mv "$app" "$work/old.app"; then
            rm -rf "$work"
            reopen
        fi
        if mv "$work/new.app" "$app"; then
            if /usr/bin/open "$app" --args --vyvanse-update "$id"; then
                remaining=30
                while [ "$remaining" -gt 0 ]; do
                    if [ -f "$stage/started" ]; then
                        rm -rf "$work"
                        exit 0
                    fi
                    sleep 1
                    remaining=$((remaining - 1))
                done
            fi
            mv "$app" "$work/failed.app"
        fi
        mv "$work/old.app" "$app"
        rm -rf "$work"
        reopen
        ;;
    *) exit 2 ;;
esac
