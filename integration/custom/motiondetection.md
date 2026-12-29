## Motion detection scripts

It is possible to run your own scripts on motion detection by adding your executable script (e.g. `.sh`)
to `config/userscripts/motiondetection`

When motion is detected, the first argument to the script will be `on` and when motion detection
ends it will receive `off`.

For example, to tell another program on your network:

```sh
#!/bin/sh

if [ "$1" = "on" ]; then
    /system/sdcard/bin/curl -s -m 10 -X POST http://192.0.2.10:8123/api/webhook/camera_motion &
fi
```

The files should be copied manually, e.g. using ftp.
