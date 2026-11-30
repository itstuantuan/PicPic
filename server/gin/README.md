# ViitorCam iOS 订阅后端（Gin 版）

独立 Go 项目。业务服务通过 HTTP 访问计费系统，通过 SQLite 保存用户订阅、计费查询结果和已验签的回调。当前可运行环境为本地模拟，配置中的商品、账号和凭证都是测试数据。

## 与标准库版对照

同级目录 ViitorCamBackend 使用 net/http。本项目业务 API 使用 Gin，默认监听 8180，模拟支付监听 8181，可与标准库版的 8080、8081 同时启动。分别从各自项目目录运行。

- main.go 的 routes 和 requireUser 展示 Gin 路由组和登录中间件；purchase 使用 ShouldBindJSON 校验购买凭证。
- membership.go 中的回调保留原始请求体验签，会员查询使用 Gin 读取查询参数。
- 两版共用相同的接口约定、SQLite 表结构和测试场景。模拟支付端仍使用标准库，方便单独比较业务 API 的实现。

## 本地运行

需要 Go 1.26、启用 CGO 的 C 编译器，演示脚本需要 Python 3。在项目目录分别打开两个终端。

```sh
go run . config.example.json mock
```

```sh
go run . config.example.json
```

第三个终端运行下列命令。演示使用默认配置，在本地创建模拟订阅并展示开通、续费和退款后的会员状态。

```sh
python3 scripts/demo.py
go test -v ./...
```

服务首次启动自动执行 migrations/001.sql。业务服务和模拟支付服务各有独立数据库，默认文件为 viitorcam.db 和 viitorcam.db.mock。测试使用临时数据库。

## 接口

业务接口使用 Authorization 请求头，例如 `Bearer local-alice`。登录态决定 userId。

| 方法和路径 | 用途 |
|---|---|
| GET /plans | 查询配置 appId 下已发布的 Apple 订阅商品，金额单位为分，billingInterval 保留上游值 |
| POST /purchase | 请求体示例 `{"productNo":"demo-month","payToken":"local-demo-fixture"}`，成功返回 subscriptionId |
| POST /restore | 请求体同购买，调用订阅 V2 时附加 payWay=6 |
| GET /me/membership | 返回本地已确认权益的 active、productNo、trial、endAt（毫秒） |
| GET /me/membership?refresh=1 | 按登录用户的已知订阅向计费系统核对，查询失败时保留已确认期限并标记 cached |
| POST /callbacks/subscription | 接收已签名的订阅回调，成功持久化返回 code=0，存储失败返回 1034 |

支付适配使用两份文档共有的商品查询接口、V2 创建订阅、V1 查询订阅。创建成功只绑定订阅编号。首购不额外创建普通订单。回调保存在 SQLite 同一事务中，同一账单的退款优先于之前的支付成功通知。仅在用户和商品对应唯一已知订阅时关联回调。没有候选项时等待创建结果，有多个候选项时保留待核对记录，可通过 refresh 按实际订阅编号查询。单订阅归属规则需要公司确认，尤其是同商品退订后重购的情况。

## 公司沙盒联调前

- 提供接口签名规范、可核对的请求和回调样例、沙盒地址及应用配置。Signer 接口用于替换模拟签名。当前仅允许回环地址，真实模式会报错。测试用 Bearer token 需替换为公司登录认证。
- 明确 Apple 首购和恢复购买的 payToken 内容、凭证验证方、同一购买重复提交时返回的订阅号，以及跨账号归属策略。本地模拟用合成凭证产生稳定订阅号。
- 给出实际 productNo 到 comboId 的映射和 billingInterval 的正式定义。配置缺失时创建订阅会报错。
- 确认回调与 subscriptionId 的稳定对应关系、通知重试、退款作用周期、升级旧套餐失效时间、关闭续费后的截止时间，以及扣费失败是否有宽限期。第一版按上游确认的周期授予权益，未实现未定义的宽限或跨套餐优先级规则。
- 验证用户离线续费后能收到新周期，漏收后查询能返回最新状态。当前提供显式 refresh 核对入口，未配置后台定时对账任务。若公司系统不能同步苹果状态，需要补接苹果服务端。

## 阶段五业务接口

客户端登录成功后使用账号平台返回的业务 token，通过 Authorization: Bearer 请求 Gin。服务端只信任验证器返回的用户编号。GET /me 返回当前 userId。GET /me/favorites 返回当前用户收藏的姿势 ID 数组；PUT 或 DELETE /me/favorites/{poseId} 收藏或取消，支持重复提交。DELETE /me/account 需要用户在设置页面确认，成功后清理本服务的用户业务记录并拒绝旧身份。

业务部署配置示例（URL 替换为实际适配器地址，数据库使用独立持久卷）：

```json
{"mode":"business","listen":"127.0.0.1:8180","database":"accounts.db","identityURL":"https://account-adapter.example/verify","deleteURL":"https://account-adapter.example/account"}
```

这两个 URL 描述本项目所需的适配器契约。真实公司接口的路径及协议需由账号团队确认。验证器接收带 Bearer 的 GET，须验证产品和 token 有效期，返回 HTTP 200 和 `{"active":true,"userId":1001}`。删除适配器接收带同一 Bearer 的 DELETE，只在当前账号和关联云数据完成清理后返回 HTTP 204，重复请求需可重试。缺少删除配置时返回 503。账号删除意图保存在 deletion_requests；若公司已经删除而本地中断，需运维核实后完成清理。旧身份禁用记录按 uid 保留，要求账号平台不复用 uid。业务模式只提供账号和收藏，订阅联调继续使用 mock 模式的独立数据库。对手机提供 HTTPS 反向代理。

从 Flutter 项目根目录执行 `python3 tool/integration/run_business.py`。脚本用临时目录和独立账号运行真实 Dart 客户端和 Gin 服务，覆盖两个账号的收藏隔离、购买、恢复和测试账号注销。
