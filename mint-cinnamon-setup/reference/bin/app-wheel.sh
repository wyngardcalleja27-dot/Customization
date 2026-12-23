#!/usr/bin/env bash
# Circular app launcher (Quickshell). Opens / closes the wheel.
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/app-wheel"
# Already running: toggle it. Otherwise start it (it opens itself on launch).
qs -p "$CONF" ipc call wheel toggle >/dev/null 2>&1 || exec qs -p "$CONF" -n -d
