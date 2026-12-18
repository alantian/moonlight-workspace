/*
 * e2e-xapp: tiny X client that puts a known picture on the host's Xvfb screen (tools/e2e).
 *
 * Layout (fractions of the window, so it survives scaling by the encoder):
 *   y in [0, 3/4):  8 vertical colour bars, 100 % saturation, left to right:
 *                   white yellow cyan green magenta red blue black
 *   y in [3/4, 1):  black strip with a white marker (width W/20) whose left edge is
 *                   x = (t * W * 3/16 per second) mod (W - W/20), t = time since start.
 * tools/e2e/client/e2e_video_check.py knows this layout.
 *
 * usage: e2e-xapp [--seconds N]     (DISPLAY from the environment, default :99)
 * Prints "e2e-xapp: drawn" once the first complete picture has reached the X server (XSync), so a
 * test can wait for the picture itself rather than for the process (lib/e2e.sh e2e_pattern_start).
 * Runs until killed (or N seconds). Also serves as the "animated X program" test app in apps.json.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const unsigned long BARS[8] = {0xffffff, 0xffff00, 0x00ffff, 0x00ff00, 0xff00ff, 0xff0000, 0x0000ff, 0x000000};

static double now_s(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double) ts.tv_sec + (double) ts.tv_nsec / 1e9;
}

int main(int argc, char **argv) {
  double seconds = 0;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--seconds") == 0 && i + 1 < argc) {
      seconds = atof(argv[++i]);
    } else {
      fprintf(stderr, "usage: e2e-xapp [--seconds N]\n");
      return 64;
    }
  }
  const char *dname = getenv("DISPLAY");
  Display *d = XOpenDisplay(dname && *dname ? dname : ":99");
  if (!d) {
    fprintf(stderr, "e2e-xapp: cannot open display\n");
    return 1;
  }
  int scr = DefaultScreen(d);
  int w = DisplayWidth(d, scr), h = DisplayHeight(d, scr);
  int bars_h = h * 3 / 4, strip_h = h - bars_h, mark_w = w / 20;
  XSetWindowAttributes at;
  at.override_redirect = True;
  at.background_pixel = 0;
  Window win = XCreateWindow(d, RootWindow(d, scr), 0, 0, (unsigned) w, (unsigned) h, 0, CopyFromParent, InputOutput,
                             CopyFromParent, CWOverrideRedirect | CWBackPixel, &at);
  XStoreName(d, win, "e2e-xapp");
  XSelectInput(d, win, ExposureMask);
  XMapRaised(d, win);
  GC gc = XCreateGC(d, win, 0, NULL);
  /* the strip is composed off-screen so a capture never sees a half-drawn marker */
  Pixmap strip = XCreatePixmap(d, win, (unsigned) w, (unsigned) strip_h, (unsigned) DefaultDepth(d, scr));
  printf("e2e-xapp: %dx%d on %s\n", w, h, DisplayString(d));
  fflush(stdout);

  double t0 = now_s();
  int redraw = 1, announced = 0;
  for (;;) {
    while (XPending(d)) {
      XEvent ev;
      XNextEvent(d, &ev);
      if (ev.type == Expose) {
        redraw = 1;
      }
    }
    double t = now_s() - t0;
    if (seconds > 0 && t >= seconds) {
      break;
    }
    if (redraw) {
      for (int i = 0; i < 8; i++) {
        XSetForeground(d, gc, BARS[i]);
        XFillRectangle(d, win, gc, i * w / 8, 0, (unsigned) ((i + 1) * w / 8 - i * w / 8), (unsigned) bars_h);
      }
      redraw = 0;
    }
    double span = (double) (w - mark_w);
    double pos = t * (double) w * 3.0 / 16.0;
    int x = (int) (pos - span * (double) (long) (pos / span));
    XSetForeground(d, gc, 0x000000);
    XFillRectangle(d, strip, gc, 0, 0, (unsigned) w, (unsigned) strip_h);
    XSetForeground(d, gc, 0xffffff);
    XFillRectangle(d, strip, gc, x, 0, (unsigned) mark_w, (unsigned) strip_h);
    XCopyArea(d, strip, win, gc, 0, 0, (unsigned) w, (unsigned) strip_h, 0, bars_h);
    XFlush(d);
    if (!announced) {
      XSync(d, False);
      printf("e2e-xapp: drawn\n");
      fflush(stdout);
      announced = 1;
    }
    usleep(1000000 / 120);
  }
  XCloseDisplay(d);
  return 0;
}
