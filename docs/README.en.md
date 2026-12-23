# AXR Tube

[Русский](../README.md) · English · [Español](README.es.md) · [Українська](README.uk.md)

**A native iPhone app with a media library and an AVPlayer-based player.** Built with Swift and SwiftUI, AXR Tube brings search, subscriptions, the playback queue and saved media together.

## What you can do

- Find videos, build a queue, and revisit your history and playlists.
- Watch in full screen or keep a mini player open. Use background audio and system playback controls.
- Open completed video and audio downloads offline. Only save media you have permission to download.
- Open full transcripts when available. The newer test build offers Copy All and Save Markdown for available text.
- Send links from other apps through the Share menu.

These are player controls; media and transcript availability depend on the source.

## A look at transcripts

Book view and adaptive layout are shown with sample text. These screenshots are from the public branch, not the latest test build. The [public-branch PDF example](screenshots/transcript-pdf.png) shows the earlier layout: the newer test build does not generate new PDF or HTML files.

<p>
  <img src="screenshots/transcript-book.png" alt="Transcript in book view" width="220">
  <img src="screenshots/adaptive-book.png" alt="Transcript with adaptive layout" width="220">
</p>

## Appearance and project status

Verified test build **5.1 (10)** includes **Light**, **Dark** and **Matrix** themes. Matrix gives text and thumbnails a green tint without changing the video. The build was installed and launched on an iPhone 17 Pro Max. This does not verify every playback scenario, including AirPlay on a TV.

**The test build and the public branch may differ.** This page does not provide ready-made IPA files or promise that every feature is in the public source.

### AirPlay in the test build

The test build is designed to restore the position if a local video actually restarts on the same AirPlay route after resuming. The build was installed and launched on an iPhone; this scenario has not yet been tested on a TV.

**Auto-pause during AirPlay** is on by default. The setting applies only during active AirPlay; turning it off does not override manual pauses or iOS system interruptions.

## Build

- Target: **iOS 26 or later**. Swift 6.2; the test build was checked with Xcode 27.3.
- Open `AxrTube.xcworkspace` and select the `AxrTube` scheme. Use your own Apple signing setup when installing on an iPhone.

## License and contact

Project code is distributed under the [GNU GPL v3](../LICENSE). [Notice](../NOTICE).

[Privacy policy](../PRIVACY_POLICY.md) · [Report an issue](https://github.com/axrbarsic/AxrTube/issues)

An independent project, not affiliated with Google LLC or YouTube.

[Russian vertical preview (MP4): a silent montage of interface screenshots, not a screen recording.](media/transcript-preview-ru.mp4)
