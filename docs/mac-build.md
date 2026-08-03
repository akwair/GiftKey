# Mac / iPhone 打包交接

## 环境

1. 安装最新稳定版 Xcode，并在 Xcode Settings 中安装 iOS 16 或更高版本模拟器。
2. 安装 Flutter stable；本项目当前验证版本为 Flutter 3.44.8、Dart 3.12.2。
3. 执行 `flutter doctor -v`，确保 Xcode 和连接的 iPhone 均可识别。

## 首次编译

```bash
cd GiftKey/app
flutter pub get
flutter test
flutter analyze
flutter build ios --release --no-codesign \
  --dart-define=GIFTKEY_API_BASE_URL=https://你的后端域名
```

`--no-codesign` 用于先验证工程和插件能够完成 Release 编译。该步骤应在功能闭环后尽早执行，不要拖到最终提交前。

## 签名与真机

1. 用 Xcode 打开 `app/ios/Runner.xcworkspace`。
2. 在 Runner 的 Signing & Capabilities 中选择团队账号。
3. 将 Bundle Identifier 从默认值调整为团队唯一标识，例如 `com.schoolteam.giftkey`。
4. 选择连接的 iPhone，执行 Product > Run。
5. 首次使用照片和通知时，分别验证允许与拒绝两种流程。

最终归档使用 Product > Archive。需要 TestFlight 时，从 Organizer 上传；初赛若不要求安装包，可保留可运行真机演示版本。

## 真机验收

- iOS 16、17 及更新系统至少各覆盖一个版本。
- 检查小屏 iPhone、6.1 英寸和大屏尺寸，无文字遮挡或键盘覆盖。
- 验证聊天文本导入、在线 OpenAI-compatible 推荐、断网离线推荐、收藏、故事发布和日期提醒。
- 验证后台地址为 HTTPS；`NSAllowsLocalNetworking` 仅用于开发阶段连接局域网服务。
- Archive 前确认 `.env`、API Key 和任何个人数据均未进入客户端工程。
