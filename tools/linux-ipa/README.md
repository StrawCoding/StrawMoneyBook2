# 在 Linux 打包 iOS 測試版

`flutter build ios` 只能在 macOS 跑。`build.py` 用 xtool 和官方原始碼自建的 `gen_snapshot` 逐步完成同樣的事，
產出**未簽章**的 release IPA（安裝工具要自己簽）。還沒有在任何實機上驗證過能啟動。

## 需要

- 與 CI 相同版本的 Flutter SDK（Linux），`flutter` 在 PATH。
- xtool 環境：`XTOOL_ENV`（預設 `/mnt/data/tmp/xtool-env`）、已用 `xtool xcode install` 裝好的 iOS SDK。
- `gen_snapshot`（見下）。
- Flutter.xcframework 由腳本從 Google 官方下載，版本取自 SDK 的 `engine.stamp`。

## 建 gen_snapshot

Dart 版本要和 Flutter SDK 一致（`bin/cache/dart-sdk/revision`）。用 depot_tools 抓原始碼約 11 GB：

```sh
gclient sync --no-history -D -r sdk@$(cat $FLUTTER/bin/cache/dart-sdk/revision)   # .gclient 指向 dart.googlesource.com/sdk.git
cd sdk
git apply /path/to/tools/linux-ipa/gen_snapshot-ios.patch   # 只改建置設定：讓 Linux host 能選 iOS 目標
python3 tools/gn.py -m product -a simarm64 --gn-args='dart_target_os_override="ios"'
buildtools/ninja/ninja -C out/ProductSIMARM64 -j 6 gen_snapshot
```

升級 Flutter 後要重建；版本不合時 `build.py` 最後的 snapshot 檢查會失敗。

## 打包

```sh
GEN_SNAPSHOT=/path/to/gen_snapshot python3 tools/linux-ipa/build.py /some/work/dir
```

## 和 Xcode 建置的差異

- 沒有 ibtool：不含任何 storyboard。視窗與 `FlutterEngine` 由產生出來的 `SceneDelegate` 用程式建立，啟動畫面是空白的 `UILaunchScreen`。
- 沒有簽章與 entitlements：iCloud 不可用；`SMBKeychainGroup` 留空，所以主畫面小工具拿不到數字。
- 圖示不做 tree shaking；沒有 dSYM，`App.framework` 沒有 strip。
- 資產由 `flutter build bundle` 產生，再換上 iOS 的 `NativeAssetsManifest.json` 與 Metal shader。
- 有建置 hook 的套件只處理 `objective_c`，出現其他的會直接失敗。
