# 轻舟校园 (Qingzhou Campus) v2.0

轻量、纯净、零第三方后台的 **Android + iOS** 跨端校园助手，全新自建架构（MIT 协议）。

## 核心功能

1. **正方教务系统（5 合 1，默认适配许昌学院并支持自定义网址）**
   - **周课表**：RSA PKCS#1 v1.5 加密直连登录 + 自动验证码 + 应用内网页登录兜底，可视化 12 节周课表与周次切换；
   - **成绩与 GPA**：支持单学期与全部历史成绩查询，自动统计加权 GPA、总学分、课程数与未通过数；
   - **考试安排**：考场、座位号、时间及开考倒计时；
   - **空闲教室**：自动读取校区与教学楼，按周次 / 星期 / 节次查询空闲自习教室；
   - **学籍与教务公告**：学籍信息与教务处最新通知。

2. **超星学习通**
   - 支持 **手机号 + 密码（AES-128-CBC）** 与 **App 扫码登录（`/createqr` + `/getauthstatus/v2`）**；
   - **作业 DDL 看板**：自动汇总全部课程未交/已交作业及截止时间；
   - **通知中心**：支持关键词搜索、未读筛选与详情查看。

3. **淘宝 / 菜鸟 / 拼多多 / 京东 快递与直出身份码（免跳转购物 App）**
   - 应用内 WebView 登录自动采集 Cookie（仅加密保存在本机 `FlutterSecureStorage`）；
   - **淘宝 / 菜鸟**：直连官方 MTOP 接口，原生渲染高清 **CODE128 条形码**（点击全屏白底放大供驿站扫码枪扫描）与待取包裹；
   - **拼多多**：直连官方身份码与多多驿站包裹接口，原生渲染高清条形码与取件码；
   - **京东**：支持直连身份码 + 应用内无感内嵌官方身份码与物流查询页；
   - **取件短信识别**：剪贴板一键解析各平台取件短信并管理取件码。

## 本地协议实验台

项目内置零外部依赖的 Node.js 本地实验网站，可在电脑浏览器直接验证协议：

```bash
node lab-web/server.mjs
# 访问 http://127.0.0.1:3456
```

## 本地构建

```bash
flutter create --org com.qingzhou --project-name qingzhou_campus --platforms=android,ios /tmp/qz_native
cp -r /tmp/qz_native/android /tmp/qz_native/ios .
python3 tool/setup_native.py
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

## 隐私说明

所有账号密码、Cookie 与课表缓存均严格保存在用户本地设备，不上传、不经过任何第三方服务器。
