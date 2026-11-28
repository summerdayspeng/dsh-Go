# 在 fork 里打鸿蒙 HAP（未签名，全托管）

`.github/workflows/hap-unsigned.yml` 不需要自托管机器：

- **macOS 托管 job**：编 Dart AOT（oh-flutter 的 AOT 工具只有 macOS 版）；
- **ubuntu 托管 job**：下载公开的 OpenHarmony 7.0 / API 26 SDK，从官方 1.4.0 HAP 取 Node
  原生库（1.4.0→1.4.1 原生层未变），从源码合成 1.4.1 运行时，组装**未签名** HAP。

产物：`dsh-go-ohos-<sha>-unsigned-hap`（14 天）。

## 触发

- 手动：Actions → **HarmonyOS HAP (unsigned)** → Run workflow；
- 或推送 `v*` tag。

首次运行会下载约 3.2 GB SDK；之后命中 Actions 缓存。

## 签名与安装

用 DevEco Studio 或 `hap-sign-tool` 以你的证书签名。要点：

- HAP 必须与**已安装应用同一证书**，否则系统安装器报签名不一致；
- 第一次从别的证书（例如官方测试包）切过来，需要先卸载旧版，卸载会清空数据；
- 未签名 HAP 不能直接安装。

## 应用内更新

App 检查官方 Releases（`ccch1mneyyy/dsh-Go`），拿到 HAP 就下载并交系统安装器；没有就
只打开发布页。要让它生效：

1. 把**签名后**的 HAP 以 `dsh-go-<version>-ohos-unsigned.hap` 附到 Release；
2. 资产要带 SHA-256（GitHub API 的 `digest`，或 Release 附 `SHA256SUMS`）；
3. `app/ohos/AppScope/app.json5` 的 `versionName`/`versionCode` 低于 Release。

## 版本号

- `app/pubspec.yaml` 的 `version:` 与 `app/lib/state/app_info.dart` 的默认值同步；
- `app/ohos/AppScope/app.json5` 的 `versionName` 取主版本，`versionCode` 递增。

## 已知限制

- 产物未签名，未走应用市场；
- 首次构建依赖官方 1.4.0 HAP 里的原生库；若上游原生层变化，需要改成自建原生库；
- 系统安装是弹窗确认，不是静默安装。
