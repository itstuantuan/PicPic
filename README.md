# PicPic

Flutter 姿势引导相机。选择一个人偶，点击顶部提示查看三个动作步骤，拖动、双指缩放或旋转人偶。工具栏支持网格、镜像和透明度。使用实时取景拍照后，可把没有人偶的原始照片保存到系统相册。支持三秒倒计时。

在真机上运行：

    flutter pub get
    flutter run

无摄像头或相机权限未开启时，可选择示例取景，使用项目自带的街景和24 款姿势人偶试用。示例快门仅预览。

    flutter analyze
    flutter test

## iOS 真机 Release 包

在项目根目录运行以下命令，使用当前开发团队的签名导出供已注册 iPhone 安装的 IPA。

    flutter build ipa --release --export-options-plist=ios/ExportOptions-development.plist

产物位于 `build/ios/ipa/PicPic.ipa`。要从 VS Code 直接启动 Release 版，选中已连接的 iPhone，再运行「PicPic · 真机 Release」。
