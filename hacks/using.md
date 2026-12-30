# How to use it

Made by AI (Claude).

## Update

**Update > Check for updates**. Settings and passwords stay as they were. **All versions** shows
the list, to install an older one. The page says when a restart is needed as well.

Where updates come from is in `config/update.conf` on the card: `UPDATE_REPO` and
`UPDATE_BRANCH`. `master` has the versions for everybody.

Versions 2.1.0 to 2.3.0 stop at "Starting": copy the files to the card once. The
`autoupdate.sh` of the original project fetches the old firmware: do not run it.

## Sound and talking

Video with sound: `rtsp://<camera>:8554/unicast` (PCM, PCMU, OPUS or MP3; no AAC). Use PCM or
PCMU for Home Assistant: its live view (WebRTC) has no sound with MP3.

* **Microphone volume:** 60 is neutral. Each 20 more is about twice as loud.
* **Listen**, on the Live page, plays the sound of the camera in the browser.
* **Talk**, on the Live page, needs the page to be opened with `https`. The browser warns about
  the certificate because the camera makes its own.
* **Talk from Home Assistant**, in **RTSP**, opens port 8555, with the same video and login plus
  a track for your voice (ONVIF Profile T, G.711). Without an RTSP password, anyone on your
  network can talk through the camera.
* **Echo cancellation** works with PCM and PCMU: the microphone then uses 8000 Hz, whatever
  "Sample rate in" says. It is for the voice that comes out of the camera's speaker. A phone
  next to the camera can still howl: move it away.

New installations start with 1280x720, 2000 kbps, VBR, 15 frames per second and PCM sound.

## Recording all the time

**Live > Record all the time** (off by default) saves everything on the card, with sound, in videos
of one minute, as the Yi cameras do. It is kept after a restart, and Home Assistant can turn it on
and off with the MQTT switch "Recording".

* The videos are in **Events**, by hour. The ones with a picture have movement (motion detection
  must be on). There are no separate motion videos while it is on.
* The last video appears when its minute is over. After a power cut, only that minute is lost.
* At 2000 kbps a day needs about 22 GB: a 16 GB card holds about 16 hours, a 128 GB card about 5
  days. The oldest videos are deleted when the card is almost full, or after the "Days of videos to
  keep" of the **Motion** page.
* If it stops, the reason is in **Logs > motion**.

## Recorded videos

Motion videos have sound when **Motion > Record from the video stream** is on.

In **Events**, each video has **Save**, which copies it to your phone or computer, and
**Delete**. **Delete all of these** deletes the videos of the day (or hour) on the screen. Both
ask first, and what is deleted cannot be recovered.

## Movement

**Live > Movement > Calibrate on start** (off by default): every time it starts, the camera turns
to its ends and then goes to the "home" position, which you choose with **Save home**. Motion
detection waits until it is done. Leave it off if your camera has no mechanical ends.

## What it does by itself

* **Network:** when the router stops answering, the Wi-Fi starts again after 3 minutes and the
  camera after 10. If that does not help, it tries after 1 hour and then every 6. It does not
  restart while somebody is on the camera's own network. To turn it off, add `netwatch=off` to
  `config/wifi.conf`.
* **Card space:** with less than 5% free, the oldest recordings, pictures and timelapses in `DCIM`
  are deleted. Nothing outside that folder is. Change it in **Configurations > SD card** (1 to 50).
* **Card errors:** every restart checks a FAT card and repairs it. What it recovers goes to
  `DCIM/Recovered`. The result is in **Logs > reboot**. A large card takes longer.
* **Video:** when the video stops, or starts without the sound, it is started again.
* **Logs:** cut at 256 KB. `log/watchdog.log` on the card says what was done and when.

## Good to know

* If the light blinks orange fast after a restart, the camera did not find the SD card and
  started the original firmware: cut the power for a few seconds.
* If you come from the original project, delete `telegram.conf`, `matrix.conf` and
  `sendmail.conf` from `config/`, and the `dropbox_` lines of `motion.conf`: they may hold
  passwords.
* An old web server configuration is kept as `config/lighttpd.conf.old`, and an old 1024-bit
  certificate as `lighttpd.pem.old`.
* `--tls-version tlsv1` in `MOSQUITTOOPTS` is no longer accepted.
* The camera's page cannot be embedded in another site.

## Not seen yet on a real camera

These passed the tests on a computer. If you see them work, or not, tell us: recording all the time,
echo cancellation, the recovery of the Wi-Fi and the cleaning of a full card.
