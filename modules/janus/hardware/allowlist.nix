# SPDX-License-Identifier: Apache-2.0
# USB and I²C identities from docs/10-hardware-support.md §4.3.
# `modes` is copied from that table. A row with more than one mode does
# not pick one: janus.hardware.peripherals.<name>.wwan.mode = "auto" is
# rejected until the user names a mode.
{
  usb = {
    "0bda:8153" = {class = "nic";};
    "0bda:8156" = {class = "nic";};
    "0b95:1790" = {class = "nic";};
    "0e8d:7612" = {
      class = "wifi";
      capabilities = ["ap" "sta" "concurrent"];
    };
    "0e8d:7961" = {
      class = "wifi";
      capabilities = ["ap" "sta" "concurrent"];
    };
    "0bda:8812" = {
      class = "wifi";
      unsupported = true;
    };
    # One driver, rtl8xxxu. docs/10 §4.4, D-0063, D-0070, D-0074.
    # 8176 and 8179 are stations. 818b, f179, and b711 are either role.
    # b711 is the radio. 1a2b is the CD-ROM id and is not a match.
    "0bda:8176" = {
      class = "wifi";
      capabilities = ["sta"];
    };
    "0bda:8179" = {
      class = "wifi";
      capabilities = ["sta"];
    };
    # 2.4 GHz WPA2 HT20. channel auto is 6. docs/10 §4.4.
    "0bda:818b" = {
      class = "wifi";
      capabilities = ["ap" "sta"];
      bands = ["2g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13];
    };
    "0bda:f179" = {
      class = "wifi";
      capabilities = ["ap" "sta"];
      bands = ["2g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13];
    };
    # RTL8188GU / RTL8710BU. The cold plug is 0bda:1a2b. docs/10 §4.4, D-0074.
    "0bda:b711" = {
      class = "wifi";
      capabilities = ["ap" "sta"];
      bands = ["2g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13];
    };
    "05c6:90b6" = {
      class = "wwan";
      modes = ["ecm" "ncm" "rndis"];
    };
    # OpenLuat Air600E-EA uses this ID. AT ports are CDC ACM. docs/10 §4.14.
    "19d1:0001" = {
      class = "wwan";
      modes = ["ecm" "ncm" "rndis"];
      serial = "acm";
    };
    "12d1:14dc" = {
      class = "wwan";
      modes = ["ecm" "rndis"];
    };
    "12d1:1f01" = {
      class = "wwan";
      modes = ["ecm" "rndis"];
    };
    "12d1:1506" = {
      class = "wwan";
      modes = ["ncm"];
    };
    # EC25, EC20 R2.0 Mini PCIe (EC20CEFA-MINIPCIE-C), and
    # EC20CEHDLG-128-SNNS1. lsusb names the ID EC25. docs/10 §4.14.
    "2c7c:0125" = {
      class = "wwan";
      modes = ["qmi"];
    };
    # EC20-CE R1.0 Mini PCIe (EC20CEA-MINIPCIE-C). AT is qcserial.
    "05c6:9215" = {
      class = "wwan";
      modes = ["qmi"];
      serial = "qcserial";
    };
    # Dell DW5550 / 2XGNJ / Ericsson F5521gw. NCM, then AT*ENAP. ADR-0038.
    "413c:818d" = {
      class = "wwan";
      modes = ["ncm"];
      serial = "acm";
      dial = "mbm";
    };
    "2c7c:0512" = {
      class = "wwan";
      modes = ["qmi"];
    };
    "19d2:1405" = {
      class = "wwan";
      modes = ["rndis"];
    };
    "0a12:0001" = {class = "bluetooth";};
  };

  # Onboard radios. docs/10 §4.7, §4.10, and §4.12. Not a USB id.
  onboard = {
    "rpi-zero-2w" = {
      class = "wifi";
      driver = "brcmfmac";
      capabilities = ["ap"];
      bands = ["2g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13];
    };
    # Pi 3 and Pi 3+. docs/10 §4.12. The profile is also the Pi 2 v1.2,
    # which has no radio. 2.4 GHz is the band both soldered chips share.
    "rpi3" = {
      class = "wifi";
      driver = "brcmfmac";
      capabilities = ["ap"];
      bands = ["2g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13];
    };
    # Pi 4 and CM4. docs/10 §4.12. A CM4 without the chip leaves match.onboard unset.
    "rpi4" = {
      class = "wifi";
      driver = "brcmfmac";
      capabilities = ["ap"];
      bands = ["2g" "5g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13 36 40 44 48 149 153 157 161 165];
    };
    # AP6256 on the ROCK Pi 4C. docs/10 §4.10. HT20, same hostapd shape as §4.7.
    "rockpi-4c" = {
      class = "wifi";
      driver = "brcmfmac";
      capabilities = ["ap"];
      bands = ["2g" "5g"];
      security = ["wpa2"];
      channels = [1 2 3 4 5 6 7 8 9 10 11 12 13 36 40 44 48 149 153 157 161 165];
    };
  };

  # INA219 profiles. docs/10 §4.5. Address 0x43 stays unarmed.
  i2c = {
    "0x40" = {
      class = "power";
      dischargeSign = "negative";
      armShutdown = true;
    };
    "0x43" = {
      class = "power";
      dischargeSign = null;
      armShutdown = false;
    };
  };
}
