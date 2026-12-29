# Installation of the microSD bootloader

1. Download the CFW-Binary for your Camera

    Name | SHA3-256
    --- | ---
    [Xiaomi DaFang](/hacks/cfw/dafang/cfw-1.3.bin) | d45826d5b471564366b3b9435509df7e8a2c0720656ea2b4bcac6dd0b42cc3eb
    [Xiaomi XiaoFang T20](/hacks/cfw/xiaofang/cfw-1.0.bin) | 333053c3e98af24e0e90746d95e310a3c65b61f697288f974b702a5bcbba48a9
    [Wyzecam V2](/hacks/cfw/wyzecam_v2/cfw-1.2.bin) | 3b2deb32d0cd3ef75afef8788854883d868c09cf78c690f4b78fc26862793af3
    [Neos SmartCam](/hacks/cfw/neos_smartcam/cfw-1.0.bin) | 141072077ad12e343d90c7905d0f747e5dfa07853f013328638fb16cbe26a2cd
    [Wyzecam Pan](/hacks/cfw/wyzecam_pan/cfw-1.0.bin) | f76990d187e763f160f5ad39331d6a3209d3025fe3719cb43c92dbad92cebba2
    Xiaomi XiaoFang T20L | [Start here](/hacks/install_cfw_t20l.md)
    Sannce & clones | [Start here](/hacks/install_sannce.md)
    Other Ingenic T10/T20 Device | [Start here](/hacks/newdevices.md)

2. Format your microSD to FAT32. NTFS, EXFAT etc. won't work. Try to use smaller older SD cards like 512 MB or create just a single primary 512 MB partition on it for maximum success rate.
3. Copy the CFW-Binary from step 1 to the formatted microSD card and rename it to "demo.bin". For Wyzecam v3 the filename must be demo_wcv3.bin. There must not be other files on the microSD! This is really important and it won't work if there are any other files on there.
4. Remove the power cable from the camera and plug the microSD card into the camera
5. Hold down the setup button on the camera while
6. Plugging in the USB power cable
7. Keep the setup button pressed for another 10 seconds
8. Wait until the firmware has finished flashing (like 3 minutes). You can disconnect the power as soon as the base starts moving (DaFang/ Wyzecam Pan).
9. Remove the microSD card and power up the camera
10. You should see the blue led shining for 5 seconds (not blinking) **before** the base starts moving (DaFang/ Wyzecam Pan). If not, something went wrong. You should try another microSD card and look at the community tips at the bottom of the page. Start over from step 1.

## Installation of the new Firmware

1. Download the repository as a zip file (**Code > Download ZIP**), or clone it. If you clone it on
   Windows, make sure that nothing gets Windows line endings.
2. Copy everything **inside** the "firmware_mod" folder to the **root** of the microSD card:
   `run.sh` must be in the root, not inside a folder.
3. Put the card in the camera and start it. Wait up to 5 minutes: the first start creates a
   certificate.
4. Connect to the Wi-Fi network `dafang-<MAC>` (password `ismart12`) and open `http://10.0.0.1`.
   User `root`, password `ismart12`. On a phone, turn mobile data off.
5. In **Configurations**, **change both passwords** and, if you like, the user name of the web page
   and the network name of the camera. Then enter your Wi-Fi (2.4 GHz, WPA2). The camera joins it
   after about 30 seconds. If the name or the password is wrong, its own network comes back after a
   minute or so.

The warning of the browser about the `https` certificate is normal: the camera makes its own.

## Updating the microsd-bootloader

Usually, its not required to update the microsd-bootloader. However, if you are using the original firmware, you may be interested in the new version.
You can just update through the MI-Home App.

If you are on original firmware below 5.5.200, you will have to "reflash" the microsd-bootloader afterwards
If you are on original firmware 5.5.200 and update to 5.5.243, the bootloader won't be affected.

## Updating Firmware

From 2.3.1 on, use **Update > Check for updates** in the web page.

From the original Xiaomi-Dafang-Hacks:

1. Turn the camera off and copy the whole card to a computer as a backup.
2. Copy everything inside "firmware_mod" over the card and replace the files, **except** the
   `config` folder and `etc/passwd` and `etc/shadow`: from `config`, copy only the files that end in
   `.dist` and `config/autostart/watchdog`. That way your settings and passwords stay.
3. Start the camera and see [Good to know](/hacks/using.md#good-to-know).

## Uninstallation

Remove the "run.sh" file from the microSD card.

## Community Tips

1. Use microSD cards smaller than 1 GB such as 512 MB and overwrite the same cards to minimize variations. Formatting only the first 512 MB has also worked for some people.
2. If the bootloader step is not working, double check the microSD card again for files or folders created by the stock firmware. (Sometimes if your timing is off with the setup press the camera will create a time stamp related folder that needs to be deleted before trying again).
3. Make a note of the MAC for the camera and if possible set up DHCP to assign a specific IP address that can be monitored visually in DHCP logs.
4. Start with fewer entries in your wpa_supplicant.conf to isolate WiFi issues.
5. SD card troubles may be fixed by formatting the card using the <https://www.sdcard.org/downloads/formatter/>official SD Memory Card Formatter</a>

```
ctrl_interface=/var/run/wpa_supplicant
ctrl_interface_group=0
ap_scan=1

network={
 ssid="enteryourssidherebutrememebertokeepthequotes"
 psk="enteryourpasswordherebutremembertokeepthequotes"
  key_mgmt=WPA-PSK
}
```


5. Inspect you sdcard for log/startup.log

If your Wi-Fi WPA setup uses protocol WPA2, add proto=WPA2 under ssid=
```
ctrl_interface=/var/run/wpa_supplicant
ctrl_interface_group=0
ap_scan=1

network={
ssid="enteryourssidherebutrememebertokeepthequotes"
        # Uncomment to connect to Hidden SSIDs
        #scan_ssid=1
        key_mgmt=WPA-PSK
        pairwise=CCMP TKIP
        group=CCMP TKIP WEP104 WEP40
        psk="enteryourpasswordherebutremembertokeepthequotes"
        priority=2
        proto=WPA2
}
```

5. Inspect you sdcard for log/startup.log

### Advanced Installation

Attention: For experienced users/developers only:
[Start here](/hacks/install_sdcard.md)
