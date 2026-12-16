# Nicotine Remote

An iPhone app for controlling HomePods that run [Nicotine](https://github.com/UnbendableStraw/HomePod-Hospital).
It talks to each pod over your local network.

## iPhone (version 4.0)

- Now playing, volume, equalizer with your own presets, Sound Glow
- All pods at once: room volume, scenes, copy settings, sleep timer
- Room editor: left, right, center, surround
- Live meters, Wi-Fi, boot sound, backup and restore, logs, terminal

## Install

Download [Nicotine.ipa](https://github.com/Stefannnn1234/Nicotine-Remote/raw/main/Nicotine.ipa) and sideload it. No building needed.
It needs iOS 15 or later.

## Building from source (optional)

Builds on Linux with clang, lld, Python 3 with Pillow and an iPhoneOS 26.2 SDK.
Run `IOS_SDK=/path/to/iPhoneOS26.2.sdk python3 ios/build.py`, then sideload `ios/Nicotine.ipa`.

## Note

Pods running Nicotine have no login, so anyone on the same network can control them.
Settings backups contain your Wi-Fi password. Don't commit or share them.
