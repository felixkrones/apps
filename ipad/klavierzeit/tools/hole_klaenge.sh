#!/bin/sh
# Lädt das freie Soundfont (32 MB), falls es fehlt.
cd "$(dirname "$0")/../Klavierzeit/Resources" || exit 1
[ -f GeneralUser-GS.sf2 ] || curl -fL -o GeneralUser-GS.sf2 https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2
