# Leaf Doctor: Android Studio project (Flutter)

How to open, run, test and build it: see the README one folder up.

| Folder | Content |
|---|---|
| `lib/core` | decision rule (`verdict.dart`), models on the phone (`offline_model.dart`), leaf alignment (`vein.dart`), boxes (`lesions.dart`), server calls, history |
| `lib/ui` | the pages |
| `assets/rice` | RiceVeinNet, the leaf finder and YOLOv8-Nano as TFLite files, with their limits in `app_config.json` |
| `assets/model` | the general model for the other crops |
| `assets/knowledge` | names, signs and first steps for every disease in Bangla and English, with sources |
| `test`, `integration_test` | tests on the computer and on a phone |

`app_config.json`: `reject_below_confidence` = sure from here, `likely_from_confidence` = "probably" from here, below it "not sure".
The same rule is in `server/app/engine.py`.
