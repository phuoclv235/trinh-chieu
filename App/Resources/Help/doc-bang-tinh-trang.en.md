# Read the Status Board
See which device just dropped, whether the Mac is struggling and what to do, in the middle of a service.

Open it with **Help** › **Status Board** (⌥⌘I). The board only reads measurements while it is open, so keeping it open for the whole service does not slow the Mac down.

## Glance at the top

The top line is the verdict: "Devices and the Mac are running normally", or the number of things to check. If there is something, read the orange or red rows below.

## Devices and connections

Each row is a role: speakers, the screen of an output, camera, audio input, library drive, network, Zoom Bridge, external control surface, USB-DMX cable, node. The strip covers the last 10 minutes, one bar per 10 seconds; an empty bar is when the device was missing.

| Status | Meaning | What you do |
| --- | --- | --- |
| **OK** | The device is present | Nothing |
| **Back at 09:21** | It dropped and came back at that time | After the service, check that device's cable |
| **Missing** | It is gone now | Follow the hint right under the row |
| **Unstable** | It dropped 3 times or more within 1 minute | Plug it straight into the Mac, without a hub or extension cable |

The **Drops this session** column counts drops since the app opened. When a device is unstable, the System waits for it to settle before attaching it again, and warns only once for the whole episode.

## Machine health

1. **Frames** for each output: 30 dropped frames or more within 1 minute needs a look.
2. **Control screen**: the row turns orange if it froze in the last 10 minutes.
3. **Memory**: if it grows steadily for 20 minutes, quit and reopen the app between two items.
4. **Temperature**: if it is hot, give the Mac air and quit background work you do not need.
5. **Free space (library drive)**: below 5 GB, clear some files or pick another drive.

## Remove the library drive safely

Quit the app or switch the library to another drive before you eject the drive, because macOS does not let you eject the drive holding the library while the app is open. If the drive drops during a service, the library already open keeps projecting; plug it back in and the System keeps watching the library.

## Session timeline

Each line has the time, an event code (such as `lib-001`) and what to do. Filter with **All**, **Warnings and errors**, **Errors only**.

If something looks odd, click **Mark This Moment** (⌥⌘J), so you know where to look after the service. If you need help, click **Export diagnostics bundle…**: the bundle hides keys, emails, the Mac's name and home folder paths before it is saved.

See also: When something goes wrong · When the system stops suddenly
