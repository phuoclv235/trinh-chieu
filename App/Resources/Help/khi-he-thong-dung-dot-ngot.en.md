# When the system stops suddenly

The system has a small companion process called the **Curtain**. It sits just below the picture on the LED wall and the stage display, does not appear in the Dock, and costs nothing while everything is normal.

If the system stops suddenly (crashes, or is Force Quit):

1. The LED wall and the stage display **keep the last frame**, so the congregation never sees the Mac desktop. If a video was playing, the picture holds at the most recent frame.
2. The Curtain **reopens the system right away**. The system returns the service to the slide that was live, and a banner at the top says "The system reopened itself".
3. The picture comes back to life on the LED wall once the slide is rendered, without a black frame. Video and audio restart from the start of their loop; turn interpretation and the Zoom room back on by hand.

If the system stops twice within one minute, the next launch goes into **safe mode**: the outputs are black and you restore by hand. If it keeps stopping, the Curtain stops reopening it, still holds the picture, and shows a dialog on the control screen with two buttons: **Reopen the system** (try once more) or **Drop the held picture**.

When you quit with ⌘Q, update or install a new version, the Curtain quits too and reopens nothing.

If the Curtain misbehaves during a service: go to Settings, Outputs, and turn off **Hold the picture and reopen automatically when the system stops suddenly**. The system then runs as before (a crash returns the screens to the Mac desktop).

Privacy: the held picture stays only in memory; it is never written to disk or put in a diagnostic bundle.
