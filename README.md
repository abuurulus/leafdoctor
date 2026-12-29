# Leaf Doctor (পাতা ডাক্তার)

Android app and server that name the disease of a rice leaf from a photo. Part of a final-year thesis project.

The phone answers rice photos without internet:

1. a small network finds the leaf in front,
2. **RiceVeinNet** looks at the whole photo and at the leaf turned upright along its veins, and names one of five classes
   (Bacterial Leaf Blight, Brown Spot, Insect Streak, Tungro, Healthy),
3. **YOLOv8-Nano** draws boxes around the damaged spots.

The app says *Signs of disease found* when it is sure, *Probably* with one or two names when it is less sure, and
*Not sure* otherwise. Other crops are answered by a general model that is much weaker on photos from other places, so it
often says *Not sure*. The app never gives names or doses of pesticides.

| Folder | Content |
|---|---|
| `leaf_doctor/` | the complete Android Studio project (Flutter), with the TFLite models in `assets/` |
| `server/` | FastAPI server with the ONNX models, the web version of the app and the tests |
| `Dockerfile`, `render.yaml` | everything Render needs |

## Install the app

Download `LeafDoctor.apk` from [Releases](https://github.com/abuurulus/leafdoctor/releases/latest) and open it on an Android
phone (64-bit ARM). Android asks once to allow apps from this source.

## Open it in Android Studio

Install the [Flutter SDK](https://docs.flutter.dev/get-started/install) and the Flutter plugin, then open the folder `leaf_doctor`.

```
cd leaf_doctor
flutter pub get
flutter run
flutter test --concurrency=1
flutter build apk --release --split-per-abi --target-platform android-arm64 --dart-define=LEAF_SERVER=https://leafdoctor.onrender.com
```

## Put the server on Render (free plan)

1. render.com, **New**, **Blueprint**, choose this repository, **Apply**. (Or **New**, **Web Service**, this repository,
   language *Docker*, plan *Free*, health check path `/health`.)
2. Keep the name `leafdoctor`: the address is then `https://leafdoctor.onrender.com`, which the APK already uses.
   With another address, type it in the app under Settings.
3. Open the address: the web version of the app appears. `/health` must answer `"status":"ok"`.

Expect about ten seconds for a photo on the free plan. The expert desk is at `/expert`; its password is `EXPERT_TOKEN` in the
Render settings.

## Run the server on a computer

```
cd server
pip install -r requirements.txt
uvicorn app.main:app --port 8000
```

## Models and credits

The rice models were trained on our own field photos; YOLOv8-Nano ([Ultralytics](https://github.com/ultralytics/ultralytics),
AGPL-3.0) was trained on the public dataset RiceLeafDiseaseBD. The general model was trained on public datasets, and some of
them allow only non-commercial use, so use the models for study and research. Crop pictures: Noto Emoji (Apache 2.0).
Font: Hind Siliguri (SIL Open Font License).

## Privacy

No account is needed. When rice is chosen as the crop, the photo stays on the phone. With another crop, with "I don't know"
and in the web version it goes to the server, without its GPS position; the free server forgets everything when it restarts.
This is a demonstration, not an agricultural service: a farmer should confirm the answer with the local agriculture officer (helpline 16123).
