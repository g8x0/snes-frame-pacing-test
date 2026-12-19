FRAME PACING TEST  (Windows 10/11, about 3 minutes)
===================================================

What this is
  A tiny test program that scrolls a checkerboard sideways, like a SNES game
  scrolling a level. It checks whether scrolling looks smooth on your monitor
  with a few different settings. No game or ROM needed: the scrolling test
  is included, and it was written for this kit.

Who can help
  Anyone on Windows, but it is most useful if your monitor is one of these:
    - FreeSync, G-Sync or "Adaptive Sync"
    - 120, 144, 165 or 240 Hz

Steps
  1. Unzip the whole folder anywhere (Desktop is fine).
  2. Double-click "Run Test.bat".
     If Windows shows "Windows protected your PC", click "More info",
     then "Run anyway". (The program is not signed.)
  3. Answer the first question, press Enter, and watch. The test opens a
     window four times, 30 seconds each. Don't click on it.
  4. After each one, type 1, 2 or 3 for how smooth it looked.
     On the last one it may ask to switch your screen to 60 or 120 Hz for
     30 seconds. It switches back by itself.
  5. When it says "Done", a file called frame-pacing-results.zip is on your
     Desktop.

Send the results
  Open https://github.com/rages4calm/snes-frame-pacing-test/issues/new/choose
  choose "Test results", fill in the two boxes, and drag
  frame-pacing-results.zip into the form.

What gets collected
  Your Windows version, graphics card and driver, monitor model, how it is
  connected (HDMI or DisplayPort), its refresh rates, your answers, and
  frame timing logs from the test window. Nothing else, and nothing is sent
  anywhere unless you upload the zip yourself.

To undo anything
  The test changes no settings. If your screen is ever left at the wrong
  refresh rate, restarting Windows puts it back.
