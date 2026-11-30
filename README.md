# PicPic

Flutter 姿势引导相机。选择一个人偶，点击顶部提示查看三个动作步骤，拖动、双指缩放或旋转人偶。工具栏支持网格、镜像和透明度。使用实时取景拍照后，可把没有人偶的原始照片保存到系统相册。支持三秒倒计时。

首次启动按设备系统地区选择登录方式。中国大陆（CN）使用 +86 手机号和短信验证码，其他地区使用 Google。登录成功后进入相机，重启恢复会话，顶部退出按钮可清除本机登录状态。

## 账号与接口配置

把 `env/development.json` 复制为 `env/development.local.json`。生产构建同样从 `env/production.json` 创建本地配置。填写账号服务分配给 PicPic 的 `API_PRODUCT`、对应平台的 `API_SECRET_KEY`，并设置 `API_PLATFORM` 为 `ios` 或 `android`。`ACCOUNT_BASE_URL` 指向账号服务，`API_BASE_URL` 填 PicPic 业务 API 地址。

Google 登录需要 Web 类型的 `GOOGLE_SERVER_CLIENT_ID`。iOS 另需绑定 `com.poseguide.picpic` 的 `GOOGLE_IOS_CLIENT_ID`；Android 需在同一 Google OAuth 项目登记包名 `com.poseguide.picpic` 和实际构建签名的 SHA-1。后端应接受对应 Web Client ID 签发的 ID token。iOS 每次切换配置文件时，先用同一份配置生成回调 scheme。

    python3 scripts/configure_google_sign_in.py --config env/development.local.json

在真机上运行：

    flutter pub get
    flutter run --dart-define-from-file=env/development.local.json

无摄像头或相机权限未开启时，可选择示例取景，使用项目自带的街景和24 款姿势人偶试用。示例快门仅预览。

    flutter analyze
    flutter test

## iOS 真机 Release 包

在项目根目录运行以下命令，使用当前开发团队的签名导出供已注册 iPhone 安装的 IPA。

    flutter build ipa --release --export-options-plist=ios/ExportOptions-development.plist

产物位于 `build/ios/ipa/PicPic.ipa`。要从 VS Code 直接启动 Release 版，选中已连接的 iPhone，再运行「PicPic · 真机 Release」。
# PicPic

Flutter 姿势引导相机。选择一个人偶，点击顶部提示查看三个动作步骤，拖动、双指缩放或旋转人偶。工具栏支持网格、镜像和透明度。使用实时取景拍照后，可把没有人偶的原始照片保存到系统相册。支持三秒倒计时。

首页、姿势库、创作和个人中心共用四个导航入口。姿势库内置 24 张原始人偶图与 76 张使用同款人偶素材重排的姿势图，包含 20 个双人参考。收藏、拍摄计划、使用次数和成片索引保存在本机 SQLite。在创作页选择单人参考照片，端侧 MediaPipe 会提取人体轮廓和关节。保存后可用自己的姿势取景。支持匹配的单人模板在相机内提供「开启动作匹配」。20 个双人模板可按取景器左位和右位分别提示。iPhone 可离线识别场景并推荐姿势。照片 Studio 和 Android 云端场景识别的服务配置见 docs/阶段5-部署与验证.md。

在真机上运行

    flutter pub get
    flutter run

无摄像头或相机权限未开启时，可选择示例取景，使用项目自带的街景和 100 个离线姿势试用。示例快门仅预览。

    flutter analyze
    flutter test
