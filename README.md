# Dafang camera firmware, yi-hack style

Custom firmware for the **Xiaomi Dafang** and other cameras with the Ingenic T20. It is a
fork of [Xiaomi-Dafang-Hacks](https://github.com/EliasKotlyar/Xiaomi-Dafang-Hacks) with the
web page, services and Home Assistant integration made to look like
[yi-hack v4](https://github.com/TheCrypt0/yi-hack-v4). The camera works on your own network,
without the Xiaomi cloud.

The changes in this fork were made by AI (Claude) and tested by the owner of the repository
on his camera.

## What it does

* Web page with Live (picture, listen, talk, movement), Events, Configurations, Logs and Update
* RTSP video with sound; talk to the camera over RTSP (ONVIF Profile T voice)
* Recording all the time, in videos of one minute with sound
* Motion detection, tracking, pictures and videos on the card, with your choice of how many
  days to keep and how much space to leave free
* Home Assistant through the [yi-hack integration](https://github.com/roleoroleo/yi-hack_ha_integration), and MQTT
* Services: HTTPD, SSH, FTP, Telnet, NTPD, MQTT and RTSP
* Updates from the page, with a list of versions to go back to
* Looks after itself: Wi-Fi that drops, a full card, errors on the card, video that stops

Email, Telegram, Matrix and Dropbox were removed. Version by version, the changes are in the
[commits](https://github.com/candidotsa/Xiaomi-Dafang-Hacks/commits/master/firmware_mod/www/version).

## Which cameras

Name | State
--- | ---
Xiaomi Dafang | Tested on **one** real camera
Xiaomi Xiaofang 1S (T20), Wyzecam V2, Wyzecam Pan, Neos SmartCam, Sannce I21AG, MixSight HX-I2110T2, WanScam HW0036, Digoo BB-M2 | Worked with the original project. **Not tested with this fork**: tell us how it goes
Xiaofang 1S (T20L) | See the [instructions of the original project](/hacks/install_cfw_t20l.md); not tested with this fork

**Do not install the latest original firmware on your camera**: it stops this kind of firmware
from working ([more about it](https://github.com/EliasKotlyar/Xiaomi-Dafang-Hacks/issues/669)).

## Start here

* [Installation](/hacks/install_cfw.md), on a new camera or a card that already works
* [How to use it](/hacks/using.md): sound, recordings, what the camera does by itself
* [Home Assistant](/integration/homeassistant/homeassistant.md)
* [FAQ](/hacks/faq.md)

**The first passwords are public (`root` / `ismart12`): change them right away.** Do not open
the camera to the internet in your router: use a VPN to reach it from outside.

## Found an error, or missing something?

Open an [issue](https://github.com/candidotsa/Xiaomi-Dafang-Hacks/issues) with the model of the
camera, the version (**Update** page), what you did and what happened. **Logs > Download all**
saves every log in one file. Read it before you attach it: it can hold the name of your Wi-Fi
and addresses of your network.

Pull requests are welcome. [`build-tools`](/build-tools/README.md) has the recipe of the
bundled programs.

## From the original project

These pages were not tested with this fork.

* [Technical information](/hacks/technical.md)
* [Your own scripts on motion](/integration/custom/motiondetection.md)
* Only the video, not the controls: [HomeKit](/integration/homekit/homekit.md),
  [OpenHab](https://community.openhab.org/t/how-to-configure-a-hacked-xiaomi-dafang-to-work-with-openhab/51121),
  [Synology](/integration/synology/synology.md), [tinyCam](/integration/tinycam/tinycam.md),
  [Zoneminder](/integration/zoneminder/zoneminder.md)

Thanks to Elias Kotlyar and everybody who made Xiaomi-Dafang-Hacks, and to the yi-hack projects.
