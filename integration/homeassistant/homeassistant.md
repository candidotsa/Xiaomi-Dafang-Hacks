# Home Assistant

Made by AI (Claude). For the firmware of this fork, 2.1.0 or newer.

## Camera, motion and controls

1. On the camera, in **MQTT**, enter the broker and set the discovery prefix to `homeassistant`.
2. In the same page, turn on **Enabled**.
3. In **Motion**, turn on "MQTT: publish motion" and "MQTT: publish picture".
4. In Home Assistant, install and add the
   [yi-hack integration](https://github.com/roleoroleo/yi-hack_ha_integration):
   IP of the camera, port 80, and the user name and password of the web page (`root` unless you
   changed it). If RTSP has a password, it must be the same.

For the live view, choose PCM or PCMU in **RTSP**: with MP3 there is no sound in WebRTC.

## Only the video

`rtsp://<camera>:8554/unicast`, with the *Generic Camera* integration or go2rtc.

## Talking (Home Assistant 2026.11 or newer)

1. On the camera, **RTSP > Talk from Home Assistant**: On. It opens port 8555.
2. In Home Assistant, turn on **Settings > System > Labs > Two-way audio**, and open Home
   Assistant over `https`: browsers need it to give access to the microphone.
3. The integration has to say that the camera can talk. Until it does so by itself, the change is
   in [`extras/yi_hack-two-way-audio.patch`](/extras/yi_hack-two-way-audio.patch). Cards with their
   own microphone button (go2rtc based) work without it.

With go2rtc, give the card the **name** of the stream. Through go2rtc's own RTSP address the voice
only passes with `backchannel=1`.
