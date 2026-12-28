# Earlier cooling on the Alienware x17 R2

This optional system service adds fan boost while the firmware profile is exactly `balanced`, on battery and AC alike. It leaves the power profile, CPU power limits and Dell's automatic fan control alone. It applies across desktop sessions and starts at boot. Expect more fan noise and potentially shorter battery life.

## Install or update

From the root of a trusted Everest checkout on the x17 R2, run the following in a terminal.

```bash
dev/macos/alienware-fans/setup install
```

The installer checks the model, sensors and automatic controls. It installs root-owned copies in `/usr/local/lib/everest-balanced-fans.py` and `/etc/systemd/system/everest-balanced-fans.service`. Run the same command after updating the controller. The desktop's apply and undo commands leave these files alone. Avoid running another fan controller at the same time.

## How it works

The service waits for kernel profile changes. On Balanced it samples the hottest of the Intel CPU package, Alienware CPU and Alienware GPU readings once a second. It applies the same boost to all four fans.

| Rising temperature | Extra boost requested |
| --- | ---: |
| Below 50 °C | 0 |
| 50 °C | 40 |
| 65 °C | 60 |
| 75 °C and up | 80 |

These are raw [Alienware WMI boost values](https://docs.kernel.org/admin-guide/laptops/alienware-wmi.html#hwmon). Actual RPM depends on the firmware. Boost 40 started all four fans in a short x17 R2 test and 80 increased their speeds. The middle level is interpolated. The service uses a three-sample median for smaller spikes and responds immediately at 75 °C. To drop one level, the temperature must stay more than 5 °C below that level's threshold for ten seconds.

Leaving Balanced or stopping the service releases its boost. A cleanup command also runs after a crash. The service records its pending boost values under `/run` so it can recover from a partial update without zeroing unrelated settings. It stops on invalid sensor data, unexpected boost values or disabled automatic control. Systemd retries after 15 seconds.

## Check operation

```bash
systemctl status everest-balanced-fans
journalctl -b -u everest-balanced-fans
cat /sys/firmware/acpi/platform_profile
grep . /sys/class/hwmon/hwmon*/fan*_boost
sensors alienware_wmi-virtual-0
```

An active service waits while any other profile is selected. Check the measured RPM as well as boost. A request alone cannot establish airflow or guarantee a particular temperature.

## Remove

```bash
dev/macos/alienware-fans/setup remove
```

## Test without changing settings

```bash
python3 -B dev/macos/alienware-fans/test_balanced_fans.py
systemd-analyze verify dev/macos/alienware-fans/everest-balanced-fans.service
```
