# Changelog

## 1.4.4

- Adjusted FFmpeg DLL loading to avoid potential conflicts with other mods
- Improved playback startup performance when starting from a non-zero position

## 1.4.3

- Fixed a crash when exiting the game

## 1.4.2

- Fixed an issue where audio file scans sometimes returned error 0

## 1.4.1

- Updated mod metadata and options for new DMF

## 1.4.0

- Optimized performance (experimental)
- [For Modders] Added audio metadata tags to file_info results
- [For Modders] Added fade_out argument to stop_file

## 1.3.1

- Fixed a compatibility issue with Simple Assets mod

## 1.3.0

- Switched to XAudio2 backend
- [For Modders] Implemented file info and wwise logging
- [For Modders] Dynamic spatial audio playback is now supported for active sounds

## 1.2.0

- [For Modders] Normalized audio path rules and glob rules
- [For Modders] Removed some unused functions

## 1.1.0

- Switched to another implementation, which should decrease the delays of sound playback

## 1.0.0

- Initial release
