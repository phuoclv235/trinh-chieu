# Camera and lyrics to Zoom

The system combines the camera picture with song lyrics or Scripture into one picture sent to Zoom. Remote attendees see the preacher or worship team, with the words in a strip along the bottom. The LED wall in the hall keeps showing large text as usual.

## Connect the camera

1. **For a real service: connect HDMI through a capture card.** If the camera is more than 3 m from the Mac, use an optical HDMI cable into a UVC capture card (for example Elgato Cam Link 4K), then plug the capture card into the Mac. This keeps 1080p at 30 fps and costs the Mac little.
2. **For a quick test: connect over USB.** Turn on USB streaming on the Sony FX30 ("USB Streaming"). Over USB the camera only offers 1080p, and 4K only at 15 fps, so the system never picks 4K automatically.
3. On the FX30, turn off **HDMI Info. Display** so the camera's overlay text doesn't appear in the picture.

## Add the camera to the system

4. In the Media panel, **Inputs** filter, **Camera** group, press **Add camera**. The first time, macOS asks for Camera permission; allow it.
5. Choose the device on the left and check the picture in the middle. Give it an easy name, for example "Pulpit camera".
6. Turn on **Main camera** for the camera filming the pulpit. Every layout with a "Main camera" region uses this camera.
7. Keep **Always ready** on: pressing it shows the picture instantly, without waiting for the camera to start.

## Choose the picture sent to Zoom

8. In the Zoom panel, **Outgoing** tab, press **Other**, and choose **Camera, text strip below** (lyrics in a strip under the camera picture) or **Camera only**.
9. The picture sent to Zoom never includes the Zoom picture, so putting the Zoom Stage on the LED never creates a feedback loop.

## When something goes wrong

- Cable or capture card unplugged: the camera region holds the last frame for 5 seconds, then goes empty; lyrics keep showing. Plug it back in, any port, and the picture returns by itself.
- A card says "Another app is using the camera": choose a different camera in Zoom, and the system takes the picture back automatically.
- A card says the frame rate doesn't match: the camera is set to 25 fps. Set the camera to 30 fps (or set Recording to 25 fps) so the picture doesn't stutter.
