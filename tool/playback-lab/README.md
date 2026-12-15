# Android TV 播放验证

在新建的 Android 11 模拟器上运行。需要支持 ARMv7 的镜像、ADB、Python 3 和带 libx264 的 FFmpeg。GitHub Actions 可用 API 30 的 Google APIs x86 镜像，准备 1280×720 横屏。

测试入口与正式版使用同一包名和构建输出位置。先保存正式版 APK，再在仓库根目录构建测试版。请勿分发测试 APK。

```sh
flutter pub get
flutter build apk --release --target-platform android-arm --split-per-abi -t tool/playback-lab/main.dart
python3 tool/playback-lab/run.py --episodes
```

脚本仅接受 Android 模拟器，要求该模拟器没有本测试的历史记录。可通过 `--apk FILE` 指定测试包。不带 `--episodes` 时跳过最后的换集检查。

测试程序加载真实的选源面板、XPath 规则引擎、WebView、播放器和 Hive 历史记录。独立入口提供固定的番剧条目和本地规则，评论和弹幕接口返回空数据。脚本在本机生成 120 秒无声音轨的 H.264 色卡，通过 `adb reverse` 和支持 HTTP Range 的回环服务提供搜索、列表、播放页和视频。

1. 遥控器向下选中来源下的唯一结果，确认后读取实际播放地址、时长和进度。
2. 暂停并检查进度保持不动。依次快进、回退、快进两次，每次跳转约 10 秒。截图中心应依次显示红、蓝、红、蓝、绿色。
3. 继续播放并等待历史进度写入。返回、停止应用进程、重新启动、再次选源，验证持久化进度、播放器起始偏移、实际位置和恢复后的绿色画面。
4. 启用换集检查后，从快捷控制选下一集，验证实际地址切换到第二集、起始偏移归零且画面恢复红色。
5. 通过快捷控制选择加速到 1.25 倍，再恢复原速。分别比较播放进度与经过的时间，核验实际倍速。

截图、采样值和运行日志保存在 `build/tv-playback/`。这套检查覆盖内置播放器的本地 HTTP 播放链路。外部站点、具体电视固件和音频输出需要另行验证。
