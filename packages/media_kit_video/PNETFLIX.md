# media_kit_video, with one change

A copy of `media_kit_video` from https://github.com/Predidit/media-kit at
`994465d9bfca3f39d0b41199d16e7fd93fe97881` (MIT, see `LICENSE`), without its
example.

The change is in `lib/src/video_controller/android_video_controller/real.dart`:
`setSize` works on Android, so the video can be drawn on a canvas larger than
itself. The television upscaler needs that. To update, copy the new version
over this folder and bring that one file's `PNetflix:` parts across.
