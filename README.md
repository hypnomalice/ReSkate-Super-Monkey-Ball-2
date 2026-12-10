# ReSkate Super Monkey Ball 2

Play the SMB2 rolling game in ReSkate with 218 stages, four monkeys, selectable ball colours, Challenge courses, pause controls, replays, music and a spectator arcade cabinet.

## Install

Download the portable Windows importer from [Releases](https://github.com/hypnomalice/ReSkate-Super-Monkey-Ball-2/releases). Extract the complete kit to a writable folder, then drag your USA Super Monkey Ball 2 GameCube ISO, RVZ or GameCube CISO onto `Build Monkey Ball.cmd`.

The importer generates a complete `MonkeyBall.zip` from your disc. Import that ZIP into ReSkate Launcher and enable one copy of MonkeyBall. Disable the earlier MonkeyBallDiscTest plugin. Open **Plugins > Monkey Ball 2** in the game.

The build runs at background CPU and disk priority and can take several minutes. Compressed images need additional temporary disk space. Choose a fresh output folder for another build.

## Release candidate

Version 0.28.0 packages the r21 gameplay code with disc conversion and setup guidance. The HUD and other graphics come from the selected USA disc, preserving the r21 screen layout. Cabinet photographs and artwork are included with permission confirmed by Sophie on 10 December 2026.

A clean disc build passed. All 218 stage bundles loaded through the native model parser, every referenced model texture was present, and animation seeking passed for all four monkeys. Live gameplay and multiplayer checks remain pending. An older replay test fails at the same assertion against both r21 and this candidate. See [verification.json](verification.json).

## Source

The converter lives in `importer/`, and the plugin template lives in `importer/template/`. To build from a source checkout, install Python 3.12 and the packages in `importer/requirements.txt`, then run

```powershell
python importer/import_smb2.py "path/to/game.iso" "path/to/new/MonkeyBall.zip"
```

The portable release includes Python, NumPy and Pillow. The DSP helper source is `importer/converter/dsp_to_wave.cpp`. The compressed-disc reader is pinned to nodtool v2.0.0-alpha.12. Its notices and the CC0 notices for the SMB2 reference projects accompany the importer.

The generated full-mod ZIP contains locally converted game assets for the user's installation. The Thunderstore candidate supplies the plugin and permitted cabinet resources, with setup guidance before a disc import.