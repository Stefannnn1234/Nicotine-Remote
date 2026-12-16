# Nicotine Remote

An iPhone app for controlling HomePods that run [Nicotine](https://github.com/UnbendableStraw/HomePod-Hospital),
Linux firmware for modded first-generation HomePods. Nicotine already has a web page. This app
gives you the same controls in a native iPhone app, plus a few things for handling several pods at once.

## Install

Download [Nicotine.ipa](https://github.com/Stefannnn1234/Nicotine-Remote/raw/main/Nicotine.ipa) and sideload it
with the tool you normally use, such as AltStore or Sideloadly. No building needed. It needs iOS 15 or later.

## First start

1. Connect your iPhone to the same Wi-Fi network as your pods.
2. Open the app and allow local network access when iOS asks.
3. Wait for your pods to appear. If one doesn't, tap **+** and enter its IP address.
4. Give each pod a name so you can tell them apart. Swipe a pod in the list to rename it.

## Features

**Playing:** track, cover art, play and pause, skip, volume and mute.

**Sound:** a 10-band equalizer with your own saved presets, loudness, bass reduction,
placement and channel settings.

**Glow:** brightness, color palettes, your own colors, modes and effects.

**Room:** choose which pod plays left, right, center or surround, and add other AirPlay speakers.

**All pods** (speaker button at the top left):

- One volume slider for everything, with a trim for each pod
- Scenes such as Movie night and Late night, or your own
- Copy sound, glow or volume limit settings from one pod to the others
- Sleep timer that keeps running after you close the app
- Warning when a pod runs hot

**Tools** (Pod tab): live meters, Wi-Fi setup, boot sound, settings backup and restore, logs and a terminal.

**Quick actions:** long-press the app icon to jump straight to a pod.

## Good to know

- This is a personal project and isn't part of Nicotine.
- Some features are new and have had little testing, especially Wi-Fi setup, restore,
  boot sound upload and live meters. Save a settings backup before you try them.
- Changing Wi-Fi can cut a pod off if something is wrong, so check the network and password.
- Pods running Nicotine have no login, so anyone on the same network can control them.
  Don't expose them to the internet.
- Settings backups contain your Wi-Fi password. Keep them private.

## Building from source (optional)

Builds on Linux with clang, lld, Python 3 with Pillow and an iPhoneOS 26.2 SDK.
Run `IOS_SDK=/path/to/iPhoneOS26.2.sdk python3 ios/build.py`, then sideload `ios/Nicotine.ipa`.
