# ViiTorCam

Flutter 姿势引导相机。选择一个人偶，点击顶部提示查看三个动作步骤，拖动、双指缩放或旋转人偶。工具栏支持网格、镜像和透明度。使用实时取景拍照后，可把没有人偶的原始照片保存到系统相册。支持三秒倒计时。

首次启动按设备系统地区选择登录方式。中国大陆（CN）使用 +86 手机号和短信验证码，其他地区默认 Google。展开「其他登录方式」可切换短信、Google、邮箱密码、微信和本机号码一键登录。两端均支持 Facebook，iOS 另有 Apple 和支付宝。登录成功后进入相机，重启恢复会话，顶部退出按钮可清除本机登录状态。

## 账号与接口配置

把 `env/development.json` 复制为 `env/development.local.json`。生产构建同样从 `env/production.json` 创建本地配置。填写账号服务分配给 ViiTorCam 的 `API_PRODUCT`、对应平台的 `API_SECRET_KEY`，并设置 `API_PLATFORM` 为 `ios` 或 `android`。`ACCOUNT_BASE_URL` 指向账号服务，`API_BASE_URL` 填 ViiTorCam 业务 API 地址。

Google 登录需要 Web 类型的 `GOOGLE_SERVER_CLIENT_ID`。iOS 另需绑定 `com.poseguide.viitorcam` 的 `GOOGLE_IOS_CLIENT_ID`；Android 需在同一 Google OAuth 项目登记包名 `com.poseguide.viitorcam` 和实际构建签名的 SHA-1。后端应接受对应 Web Client ID 签发的 ID token。iOS 每次切换配置文件时，先用同一份配置生成回调 scheme。

    python3 scripts/configure_google_sign_in.py --config env/development.local.json

所有渠道的账号接口都需要为 ViiTorCam 开通。开发、生产和不同平台分别使用对应的配置。第三方应用的服务端密钥仅配置在账号后台。

| 登录方式 | ViiTorCam 配置或开通项 |
| --- | --- |
| 手机验证码、邮箱密码 | 账号平台开通短信发送、验证码登录、邮箱密码登录。邮箱密码入口供已有账号使用。 |
| 本机号码一键登录 | 为 iOS 和 Android 分别申请融合认证方案，填写 `FUSION_SCHEME_CODE`、`TERMS_URL`、`PRIVACY_URL`。账号后台开通融合认证取 token 和校验接口。使用支持的 SIM 真机验证。 |
| Apple（iOS） | 在 App ID 和签名描述文件启用 Sign in with Apple。账号服务应验证 Apple 签发的 identity token 及其 audience，再签发业务会话。 |
| 微信 | 填写 `WECHAT_APP_ID`。iOS 填写 `WECHAT_UNIVERSAL_LINK` 并在对应域名部署 apple-app-site-association，为 App ID 开通 Associated Domains；Android 登记包名和发布签名。 |
| 支付宝（iOS） | 填写 `ALIPAY_APP_ID`，开通用户授权并登记回调 scheme（zfb 加 App ID）。账号后台负责兑换授权码。 |
| Facebook | 填写 `FACEBOOK_APP_ID`、`FACEBOOK_CLIENT_TOKEN`，在 Meta 后台登记 iOS Bundle ID 并用同一份配置运行下方回调生成脚本。iOS 使用 Limited Login，向 `/account/facebook_login` 提交 `authenticationToken` 和 `nonce`，需账号后台支持并验证。Android 登记包名和签名 Key Hash 并开通 Facebook Login。 |

iOS 配置生成命令同时写入 Google、微信和支付宝的回调配置。切换打包环境时用目标 JSON 重新执行。

在真机上运行：

    flutter pub get
    flutter run --dart-define-from-file=env/development.local.json

无摄像头或相机权限未开启时，可选择示例取景，使用项目自带的街景和24 款姿势人偶试用。示例快门仅预览。

    flutter analyze
    flutter test

## iOS 真机 Release 包

在项目根目录运行以下命令，使用当前开发团队的签名导出供已注册 iPhone 安装的 IPA。

    flutter build ipa --release --dart-define-from-file=env/production.local.json --export-options-plist=ios/ExportOptions-development.plist

产物位于 `build/ios/ipa/ViiTorCam.ipa`。要从 VS Code 直接启动 Release 版，选中已连接的 iPhone，再运行「ViiTorCam · 真机 Release」。

## Gin 会员本地联调

在同级 ViitorCamBackendGin 项目按其 README 分别启动模拟支付（8181）与业务服务（8180）。在本项目已有的 iOS 模拟器调试启动命令上追加 `--dart-define=GIN_SUBSCRIPTION_DEMO=true`。登录后点相机工具栏的「会员联调」，可以查看套餐、模拟购买、恢复和刷新会员状态。测试使用本机回环地址和独立的 local-alice 账号；此入口仅在显式启用的 debug 构建出现。

# PicPic

Flutter 姿势引导相机。选择一个人偶，点击顶部提示查看三个动作步骤，拖动、双指缩放或旋转人偶。工具栏支持网格、镜像和透明度。使用实时取景拍照后，可把没有人偶的原始照片保存到系统相册。支持三秒倒计时。

首页、姿势库、创作和个人中心共用四个导航入口。姿势库内置 24 张原始人偶图与 76 张使用同款人偶素材重排的姿势图，包含 20 个双人参考。收藏、拍摄计划、使用次数和成片索引保存在本机 SQLite。在创作页选择单人参考照片，端侧 MediaPipe 会提取人体轮廓和关节。保存后可用自己的姿势取景。支持匹配的单人模板在相机内提供「开启动作匹配」。20 个双人模板可按取景器左位和右位分别提示。iPhone 可离线识别场景并推荐姿势。照片 Studio 和 Android 云端场景识别的服务配置见 docs/阶段5-部署与验证.md。

在真机上运行

    flutter pub get
    flutter run

无摄像头或相机权限未开启时，可选择示例取景，使用项目自带的街景和 100 个离线姿势试用。示例快门仅预览。

    flutter analyze
    flutter test

## 阶段五合并后的运行与配置

登录后进入首页、姿势、创作和我的。个人设置中可以退出或发起注销。「我的收藏」在配置业务服务时按账号同步。拍摄计划、照片索引、最近使用、本机昵称、自定义姿势保存在按账号隔离的本机数据库。旧版匿名 picpic.sqlite 保留，归属未确认的数据不会自动绑定给首个登录用户。

- App 端按上面的账号说明配置登录，将 API_BASE_URL 指向 Gin 业务服务。线上地址须为 HTTPS，iOS 模拟器开发允许 127.0.0.1 的 HTTP 地址。应用使用登录时取得的业务 token。
- Gin 后端独立维护在同级目录 ../ViitorCamBackendGin，业务模式、身份验证及注销适配器的请求约定见该目录 README。账号服务尚需提供真实验 token 和注销协议。开发演示使用 mode=mock，测试用户和真实用户使用独立数据库。
- 启用 AI Studio 时，App 的 PICPIC_AI_URL 指向 AI 服务的 HTTPS 地址，同时配置 API_BASE_URL。Python 服务的 VIITORCAM_GIN_ME_URL 指向可信 Gin 的 /me，使用相同用户身份。还需要服务端的 GEMINI_API_KEY、GEMINI_EDIT_MODEL、GEMINI_SCENE_MODEL。旧匿名 Supabase 生成记录保留在原身份下。账号删除适配器应在撤销 token 前调用 AI 服务的 DELETE /me/studio-data，清理该用户的生成记录和图片。
- iOS 支持独立开启 StoreKit 订阅入口，配置见下方「Flutter 端 Apple 订阅」。真实交易仍需已配置的商品和可验单、交付权益的业务后端。
- 测试命令：flutter analyze、flutter test、python3 tool/integration/run_business.py、在 ../ViitorCamBackendGin 中执行 go test -race ./...，在安装 ../ViitorCamBackendGin/studio/requirements.txt 的 Python 环境中进入 ../ViitorCamBackendGin/studio 执行 python -m unittest。

后端上线缺口、部署步骤与验收清单见[后端上线与部署说明](docs/后端上线与部署说明.md)。

### Flutter 端 Apple 订阅

iOS 默认显示「我的 → 会员订阅」，尚未开启购买时页面提示「订阅尚未开放」。要启用购买，请在构建中传入 `--dart-define=APPLE_SUBSCRIPTIONS=true` 和指向业务服务的 HTTPS `--dart-define=API_BASE_URL=...`，登录后从「我的 → 会员订阅」进入。Gin 的 `GET /plans` 应返回本应用的订阅商品编号 productNo 和 App Store Connect 商品 ID productId。页面使用 StoreKit 查询到的商品和本地价格。

购买与恢复分别向业务服务的 `POST /purchase` 和 `POST /restore` 提交 productNo、transactionId 和插件的 serverVerificationData（payToken）。沙盒联调前请与计费团队确认接收的凭证格式。业务服务需核实交易、商品及账号归属，并在权益已交付后以 code=0 和 data.fulfilledTransactionId 回传同一交易号。此字段是 App 与 Gin 的接口约定。仅返回 subscriptionId 时，App 会保留待确认交易，可以刷新重试。服务端须按已验证的交易号幂等处理重试。本地模拟接口仍使用 GIN_SUBSCRIPTION_DEMO。
