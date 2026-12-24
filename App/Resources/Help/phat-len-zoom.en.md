# Share the Broadcast window in Zoom

The Broadcast window is a 16:9 window carrying exactly the main output's picture. Zoom shares this window, so meeting attendees see sharp text without installing anything.

1. Turn on **Broadcast window** in Settings, Outputs (the "Broadcast to Zoom and meeting software" section). A 1920 × 1080 size gives the clearest text.
2. In the Zoom meeting, press **Share**.
3. Choose the **Window** tab.
4. Choose the system's Broadcast window (Cửa sổ phát).
5. You don't need to check **Share sound**: audio goes through the mixer.
6. When showing video, check **Optimize for video clip**.

Don't hide the system with ⌘H while sharing. In tests on macOS 27, the Broadcast window stayed on screen after ⌘H, but this hasn't been tested with every Zoom version. If another window covers the Broadcast window, Zoom can still capture it; test once before the service. If you drag the window smaller than 1280 × 720, the "Broadcast" light on the toolbar turns yellow because text will be blurry for attendees.

Freeze and Rehearsal affect the Broadcast window exactly like the main output.

## Use the virtual camera

The virtual camera lets Zoom, Meet and Teams see the system's broadcast picture as a webcam named **Hệ thống: Camera ảo**, without screen sharing. The picture is identical to the Broadcast window. The camera carries no audio: audio still goes through the mixer.

1. The system must be in the **Applications** folder for macOS to allow installing the camera.
2. Go to Settings, Outputs, the **Virtual camera** row, and press **Install virtual camera…**.
3. Follow the 3 steps shown: open **System Settings**, go to **General**, **Login Items & Extensions**, and turn on the system under **Camera Extensions**.
4. In Zoom, click the arrow next to the camera button and choose **Hệ thống: Camera ảo**.

To keep a real camera for the speaker and still show content: in Zoom press **Share**, the **Advanced** tab, **Content from 2nd Camera**, then choose Hệ thống: Camera ảo.

If the text looks reversed in your own video tile: turn off **Mirror my video** in Zoom's Video settings. The text is only reversed on your side; attendees see it correctly.

When the system is closed or not broadcasting, the camera shows a "not broadcasting yet" frame. Reopen the system and the picture returns in about 1 second, without choosing the camera again in Zoom. When no software has the camera open, the system doesn't draw for the camera, so it costs nothing extra.

To remove it: Settings, Outputs, **Uninstall virtual camera…**. This is a macOS operation, so there is no Undo; you can install it again later.
