# SPDX-License-Identifier: Apache-2.0
# USB printer allowlist. docs/10 §4.15, D-0093.
# The row selects the driver. The operator does not name a PPD or a package.
# token is the device-id text for that row (T-0190). A queue that omits
# match.usbPath and match.serial binds only when exactly one discovered
# device carries that text. The USB match reads the device-id field.
# A driverless match reads the service name or usb_MDL, not a UUID (T-0191).
# One token must not contain another.
{
  # group: ipp (ipp-usb), brlaser, pcl (Ghostscript), foo2xqx.
  # ppd is the brlaser drv PCFileName. gs is the Ghostscript device.
  # usb is set only where §4.15 records an id.
  # Brother tokens are the brlaser 6.2.8 1284 MDL strings.
  models = {
    brother-hl-l2400dw = {
      group = "ipp";
      token = "HL-L2400DW";
    };
    brother-hl-l2445dw = {
      group = "ipp";
      token = "HL-L2445DW";
    };
    brother-hl-l2460dw = {
      group = "ipp";
      token = "HL-L2460DW";
    };
    brother-hl-l2350dw = {
      group = "ipp";
      token = "HL-L2350DW";
    };
    brother-hl-l2370dw = {
      group = "ipp";
      token = "HL-L2370DW";
    };
    brother-dcp-l2640dw = {
      group = "ipp";
      token = "DCP-L2640DW";
    };
    brother-mfc-l2710dw = {
      group = "ipp";
      token = "MFC-L2710DW";
    };
    brother-mfc-l2750dw = {
      group = "ipp";
      token = "MFC-L2750DW";
    };
    hp-laserjet-pro-m404 = {
      group = "ipp";
      token = "M404";
    };
    hp-laserjet-pro-4002dn = {
      group = "ipp";
      token = "4002dn";
    };
    hp-laserjet-pro-mfp-m428fdw = {
      group = "ipp";
      token = "M428fdw";
    };
    hp-laserjet-pro-mfp-m234 = {
      group = "ipp";
      token = "M234";
    };
    hp-color-laserjet-pro-3201dw = {
      group = "ipp";
      token = "3201";
    };
    hp-color-laserjet-pro-mfp-3301sdw = {
      group = "ipp";
      token = "3301";
    };
    epson-ecotank-et-2850 = {
      group = "ipp";
      token = "ET-2850";
    };
    epson-ecotank-et-2980 = {
      group = "ipp";
      token = "ET-2980";
    };
    epson-ecotank-et-3850 = {
      group = "ipp";
      token = "ET-3850";
    };
    epson-ecotank-et-4800 = {
      group = "ipp";
      token = "ET-4800";
    };
    epson-l3250 = {
      group = "ipp";
      token = "L3250";
    };
    epson-l3260 = {
      group = "ipp";
      token = "L3260";
    };
    epson-l3550 = {
      group = "ipp";
      token = "L3550";
    };

    brother-hl-l2300d = {
      group = "brlaser";
      ppd = "brl2300d.ppd";
      token = "HL-L2300D series";
    };
    brother-hl-l2320d = {
      group = "brlaser";
      ppd = "brl2320d.ppd";
      token = "HL-L2320D series";
    };
    brother-hl-l2340d = {
      group = "brlaser";
      ppd = "brl2340d.ppd";
      token = "HL-L2340D series";
    };
    brother-hl-1110 = {
      group = "brlaser";
      ppd = "br1110.ppd";
      token = "HL-1110 series";
    };
    brother-hl-1200 = {
      group = "brlaser";
      ppd = "br1200.ppd";
      token = "HL-1200 series";
    };
    brother-dcp-1600 = {
      group = "brlaser";
      ppd = "br1600.ppd";
      token = "DCP-1600 series";
    };
    brother-dcp-7080 = {
      group = "brlaser";
      ppd = "br7080.ppd";
      token = "MDL:DCP-7080;";
    };
    brother-dcp-l2520d = {
      group = "brlaser";
      ppd = "brl2520d.ppd";
      token = "DCP-L2520D series";
    };
    # brlaser 6 names this engine DCP-7080. The allowlist key stays lenovo-m7605d.
    # The recorded device-id text is MDL:DCP-7080;, the same as brother-dcp-7080.
    # A unit that reports a different string does not match when both match
    # fields are omitted. Set usbPath or serial for that unit (T-0190).
    lenovo-m7605d = {
      group = "brlaser";
      ppd = "br7080.ppd";
      token = "MDL:DCP-7080;";
    };

    hp-laserjet-p2035 = {
      group = "pcl";
      gs = "ljet4";
      token = "P2035";
    };
    hp-laserjet-p2055 = {
      group = "pcl";
      gs = "pxlmono";
      token = "P2055";
    };
    hp-laserjet-p3015 = {
      group = "pcl";
      gs = "pxlmono";
      token = "P3015";
    };
    hp-laserjet-m401 = {
      group = "pcl";
      gs = "pxlmono";
      token = "M401";
    };
    hp-laserjet-m402 = {
      group = "pcl";
      gs = "pxlmono";
      token = "M402";
    };

    # USB ids and fleet basenames are hplj1000 in foo2zjs 20210116.
    # P1007 aliases P1005. P1008 aliases P1006. A missing firmware field takes no file.
    hp-laserjet-p1005 = {
      group = "foo2xqx";
      usb = "03f0:3d17";
      token = "P1005";
      firmware = "sihpP1005.dl";
    };
    hp-laserjet-p1006 = {
      group = "foo2xqx";
      usb = "03f0:3e17";
      token = "P1006";
      firmware = "sihpP1006.dl";
    };
    hp-laserjet-p1007 = {
      group = "foo2xqx";
      usb = "03f0:4817";
      token = "P1007";
      firmware = "sihpP1005.dl";
    };
    hp-laserjet-p1008 = {
      group = "foo2xqx";
      usb = "03f0:4917";
      token = "P1008";
      firmware = "sihpP1006.dl";
    };
    hp-laserjet-p1505 = {
      group = "foo2xqx";
      usb = "03f0:3f17";
      token = "P1505";
      firmware = "sihpP1505.dl";
    };
    hp-laserjet-m1005 = {
      group = "foo2xqx";
      token = "M1005";
    };
    hp-laserjet-m1120 = {
      group = "foo2xqx";
      token = "M1120";
    };
    # P2014n carries this token. A second token P2014n would contain it (T-0190).
    hp-laserjet-p2014 = {
      group = "foo2xqx";
      token = "P2014";
    };
    # The PPD 1284 id is MDL:HP LaserJet M1132; (foo2zjs 20210116).
    # M1132s does not occur in that id (T-0196).
    hp-laserjet-pro-m1132s = {
      group = "foo2xqx";
      token = "M1132";
    };
    hp-laserjet-pro-m1212nf = {
      group = "foo2xqx";
      token = "M1212nf";
    };
  };
}
