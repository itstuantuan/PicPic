# Gin 后端正式部署

环境：Linux、systemd、Go 1.26.3+、MySQL 8、MySQL 客户端。准备正式 API 域名、HTTPS 网关及账号和计费平台的生产凭据。

### 1. 编译安装

在应用服务器执行：

```bash
git clone --branch main ssh://git@ssh.bitbucket.org:443/highras/viitorcamgo.git
cd viitorcamgo
go build -o viitorcam-api ./cmd/api
id viitorcam >/dev/null 2>&1 || sudo useradd --system --user-group --no-create-home --shell /usr/sbin/nologin viitorcam
sudo install -D -m 0755 viitorcam-api /opt/viitorcam/viitorcam-api
sudo install -m 0644 deploy/viitorcam.service /etc/systemd/system/
```

### 2. 建库建表

DBA 执行，替换数据库地址、应用服务器来源 IP 和密码：

```sql
CREATE DATABASE viitorcam CHARACTER SET utf8mb4 COLLATE utf8mb4_bin;
CREATE USER 'viitorcam'@'应用服务器来源IP' IDENTIFIED BY '生产数据库密码';
GRANT SELECT, INSERT, UPDATE, DELETE ON viitorcam.* TO 'viitorcam'@'应用服务器来源IP';
```

在源码根目录导入全部 9 张表，含两张 Apple 订阅表：

```bash
mysql -h 数据库地址 -u DBA账号 -p viitorcam < migrations/001.sql
```

### 3. 配置服务

```bash
sudo install -d -m 0750 -g viitorcam /etc/viitorcam
sudo test -e /etc/viitorcam/config.json || sudo install -m 0640 -g viitorcam config.business.example.json /etc/viitorcam/config.json
sudoedit /etc/viitorcam/config.json
```

| 配置项 | 生产值 |
|---|---|
| mode / listen | `business` / `127.0.0.1:8180` |
| database | `viitorcam:生产数据库密码@tcp(数据库地址:3306)/viitorcam` |
| skipSchemaInit | `true` |
| accountProduct | 账号平台注册的产品名，与 App 的 `API_PRODUCT` 一致 |
| accountSigningKeys | 按上线平台填写，如 `{"ios":"iOS账号签名密钥","android":"Android账号签名密钥"}` |
| upstream / appId / appSecret | Bill 正式 HTTPS 地址、应用 ID、请求签名密钥 |
| billCallbackSecret / combos | Bill 回调验签密钥、正式商品编号到套餐 ID 的映射 |

### 4. 启动并接入公网

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now viitorcam
systemctl is-active viitorcam
```

在应用服务器部署 HTTPS 反向代理，配置正式域名和证书，将请求转发到本机的 `127.0.0.1:8180`，保留 Host 和路径。App 的 `API_BASE_URL` 填正式 HTTPS 地址，Bill 商户回调地址填 `https://正式域名/callbacks/subscription`。

### 5. 验收

```bash
curl -i https://正式域名/me
curl -i -X POST https://正式域名/callbacks/subscription -d '{}'
```

服务状态应为 `active`，未登录访问和未签名回调均应返回 `401`。用正式 App 登录后验证收藏读写；完成一笔订阅后确认 Bill 回调成功、会员权益生效。
