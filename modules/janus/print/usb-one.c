/* Show libusb one USB device. CUPS serial= is not the kernel port (T-0188). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <libusb.h>

ssize_t
libusb_get_device_list(libusb_context *ctx, libusb_device ***list)
{
  static ssize_t (*real_get)(libusb_context *, libusb_device ***) = NULL;
  const char *bus_s;
  const char *addr_s;
  int bus;
  int addr;
  libusb_device **all = NULL;
  ssize_t n;
  ssize_t i;
  ssize_t keep;
  libusb_device **out;

  if (real_get == NULL)
    real_get = dlsym(RTLD_NEXT, "libusb_get_device_list");

  bus_s = getenv("JANUS_USB_BUS");
  addr_s = getenv("JANUS_USB_ADDR");
  if (bus_s == NULL || addr_s == NULL || bus_s[0] == '\0' || addr_s[0] == '\0' || list == NULL)
    return real_get(ctx, list);

  bus = atoi(bus_s);
  addr = atoi(addr_s);
  n = real_get(ctx, &all);
  if (n < 0)
    return n;

  out = calloc((size_t)n + 1, sizeof(*out));
  if (out == NULL) {
    libusb_free_device_list(all, 1);
    return LIBUSB_ERROR_NO_MEM;
  }

  keep = 0;
  for (i = 0; i < n; i++) {
    if (libusb_get_bus_number(all[i]) == bus && libusb_get_device_address(all[i]) == addr) {
      libusb_ref_device(all[i]);
      out[keep++] = all[i];
    }
  }
  out[keep] = NULL;
  libusb_free_device_list(all, 1);
  *list = out;
  return keep;
}
