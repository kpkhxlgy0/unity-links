[English](README.md)

# Unity Asset Links

让 Codex Desktop 或 Claude Code Desktop 回复中的本地文件链接在属于 Unity 项目 `Assets`、`ProjectSettings` 或 `Packages` 目录时，
通过对应的 Unity Editor 打开。`Assets` 沿用 Unity 的普通资源打开逻辑，`ProjectSettings` 打开 Project
Settings，`Packages` 打开 Package Manager；代码链接保留行列信息。

## 前置条件

- Windows 10/11。
- 已为当前 Windows 用户安装官方 Codex Desktop、Claude Code Desktop，或两者都安装。
- 使用本仓库的 Claude Tweak 0.1.4 时，需要 Claude++ 0.3.3 或更新版本以支持新版 Claude 文件引用。
- Unity 2022.3 项目。
- PowerShell 7，命令名为 `pwsh`。
- Git，用于克隆本仓库。
- 通过源码安装 Codex++ 需要 Node.js 24 或更新版本及 npm。
- 克隆仓库和下载 Codex++ 源码安装所需的依赖时需要访问互联网。

请在 Unity Links 仓库根目录运行本仓库的脚本。脚本通过 `$PSScriptRoot` 定位文件。

## 放置仓库

这个仓库是集成和安装总入口。它通过 Git submodule，将独立发布的
[Codex++ tweak](https://github.com/kpkhxlgy0/unity-links-codex) 固定在 `codex-tweak/`，将
[Claude++ tweak](https://github.com/kpkhxlgy0/unity-links-claude) 固定在 `claude-tweak/`，并将两端共用的
[Unity package](https://github.com/kpkhxlgy0/unity-links-unity) 固定在 `unity-package/`。本地安装成功后仍需
保留这个 checkout；不要把它当作可以删除的临时安装包。

组件 submodule 使用 GitHub SSH 地址。使用 `--recurse-submodules` 克隆或初始化已有 checkout 前，请先配置可用的
GitHub SSH key。

### 放在一个 Unity 项目内

适合主要服务一个项目、希望省略 `-UnityProject` 的情况。仓库必须位于 Unity 项目根目录之下、`Assets` 之外：

```powershell
$unityProject = "D:\Projects\ExampleUnityProject"
New-Item -ItemType Directory -Path (Join-Path $unityProject "Tools") -Force | Out-Null
git clone --recurse-submodules `
    https://github.com/kpkhxlgy0/unity-links.git `
    (Join-Path $unityProject "Tools/unity-links")
Set-Location (Join-Path $unityProject "Tools/unity-links")
```

`Install-UnityPackage.ps1` 会从仓库目录向上查找同时包含 `Assets`、`Packages/manifest.json` 和
`ProjectSettings/ProjectVersion.txt` 的最近项目根目录。检测不到时会报错，不会创建或猜测 Unity 项目。

### 放在 Unity 项目外

适合用一个稳定仓库服务多个 Unity 项目。此时每个项目都显式传入路径：

```powershell
New-Item -ItemType Directory -Path D:\Tools -Force | Out-Null
git clone --recurse-submodules https://github.com/kpkhxlgy0/unity-links.git D:\Tools\unity-links
Set-Location D:\Tools\unity-links
pwsh -NoProfile -File .\Install-UnityPackage.ps1 -UnityProject D:\Projects\ExampleUnityProject
```

每个桌面宿主只需按 Windows 用户安装一次各自的 ++ runtime 和 tweak junction；两端共用同一个 Unity
package，并对每个需要链接功能的 Unity 项目分别安装。

### 已有仓库

拉取拆仓改动后，先初始化固定的组件，再运行安装脚本：

```powershell
git pull --ff-only
git submodule update --init --recursive
```

路径仍为 `codex-tweak/`、`claude-tweak/` 和 `unity-package/`，因此完成 submodule 初始化后，已有 junction
和 Unity `file:` 依赖仍然有效。组件缺失时，维护脚本会打印准确的初始化命令，但不会自动获取或修改 Git 状态。

### 直接安装组件

Codex++ 商店用户只安装 `unity-links-codex`；Claude++ 组件当前通过总仓库 junction 安装，不通过 Tweak
Store。Unity Package Manager 用户只安装 `unity-links-unity`。
当前稳定版带标签的 Git URL 为：

```text
https://github.com/kpkhxlgy0/unity-links-unity.git#v0.2.5
```

需要 Windows tweak junction 管理脚本、本地 `file:` 依赖、集成测试，或针对固定组件组合开发时，使用本总入口仓库。

## 首次安装

如果使用 Codex Desktop，请下载并解压[最新稳定版 Codex++](https://github.com/kpkhxlgy0/codex-plusplus/releases/latest)
的源码压缩包，或检出该版本的标签。关闭 Codex Desktop，然后在 Codex++ 源码根目录运行官方安装脚本。

```powershell
pwsh -NoProfile -File .\install.ps1
```

安装成功后，回到 Unity Links 仓库根目录，创建 Codex tweak junction。

```powershell
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1
```

如果使用 Claude Code Desktop，请运行 Claude++ 正式 Windows 发布包自带的 `install.ps1`。安装完成后，
回到 Unity Links 仓库根目录，创建 Claude tweak junction。

```powershell
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1
```

重启 junction 发生变化的宿主。Codex 与 Claude junction 相互独立，可以同时存在。

然后为当前 Unity 项目安装 package。仓库位于该项目内部时不传参数：

```powershell
pwsh -NoProfile -File .\Install-UnityPackage.ps1 -CheckOnly
pwsh -NoProfile -File .\Install-UnityPackage.ps1
```

仓库位于项目外，或要安装到其他项目时，两个命令都传入显式路径：

```powershell
pwsh -NoProfile -File .\Install-UnityPackage.ps1 `
    -UnityProject D:\Projects\AnotherUnityProject -CheckOnly
pwsh -NoProfile -File .\Install-UnityPackage.ps1 `
    -UnityProject D:\Projects\AnotherUnityProject
```

打开对应 Unity 项目，等待 Unity 完成 package 编译，并确认 Console 没有该 package 的编译错误。如果使用
Microsoft Store 版，请保留原应用的注册状态，并从 Windows 开始菜单启动 `Codex++`。这个快捷方式会使用
应用的包身份启动受管镜像。

## 日常维护

### Codex Desktop 更新后

Codex Desktop 更新后，先关闭应用，再使用 Codex++ 官方修复命令恢复 patch 并刷新启动入口。

```powershell
codexplusplus repair
```

Microsoft Store 版安装或修复成功后，Codex++ 会自动清理同一包系列和架构下未使用的旧镜像，并保留当前镜像和
仍在运行的镜像。详见 [Codex++ 的 Microsoft Store 说明](https://github.com/kpkhxlgy0/codex-plusplus#where-files-live)。

### 移动仓库

移动仓库后，旧 junction 和 Unity manifest 中的相对 `file:` 路径不会自动跟随。保留旧目录，直到以下步骤都成功：

1. Codex 使用本仓库时，在新目录运行 `Inject-CodexPlusPlus.ps1`。
2. Claude 使用本仓库时，在新目录运行 `Inject-ClaudePlusPlus.ps1`。
3. 对每个受影响的 Unity 项目重新运行 `Install-UnityPackage.ps1`；不在其项目目录内时传 `-UnityProject`。
4. 打开这些项目并等待 Unity 重新解析 package，确认无误后再删除旧目录。

### 只管理 Unity Links tweak junction

`Inject-CodexPlusPlus.ps1` 用于创建或修复本仓库的 tweak junction。首次安装 Codex++ 成功后运行一次。
junction 缺失或仍指向旧仓库位置时，再运行该脚本。

```powershell
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1
```

如需只移除该 junction：

```powershell
pwsh -NoProfile -File .\Uninject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Uninject-CodexPlusPlus.ps1
```

如果 tweak 路径是实际目录或不受支持的链接，脚本会报告 `UnsafeLink`。修改 junction 后，重启 Codex 以加载或卸载 tweak。

Claude 在自己的 runtime 根目录使用相同的 junction-only 流程：

```powershell
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1
pwsh -NoProfile -File .\Uninject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Uninject-ClaudePlusPlus.ps1
```

这些脚本只管理 `%APPDATA%\claude-plusplus\tweaks\com.kpk.unity-asset-links`，不会调用 Claude++ 安装流程、
控制 Claude 进程或改动 Codex junction。Claude junction 变化后重启 Claude。

Unity package 的移除与 tweak junction 的移除相互独立。要移除 package，只删除目标项目 manifest 中的
`com.kpk.codex-unity-link` 条目，然后让 Unity 重新解析。

## Unity manifest 写入

`Install-UnityPackage.ps1` 只插入或更新 `Packages/manifest.json` 中的 `com.kpk.codex-unity-link`，并生成相对于
目标项目 `Packages` 目录的 `file:` 路径。它不写 `Packages/packages-lock.json`，该文件仍由 Unity 维护。

如果 manifest 带有 ReadOnly 属性，脚本不会自行清除：受版本控制管理时先按当前系统的 checkout 流程使文件可写；
文件不受版本控制管理时可自行清除 ReadOnly。Windows ACL 拒绝写入会作为另一类错误报告。写入或写后校验失败时，
脚本会恢复原始字节。`-CheckOnly` 只读取并报告 `Current` 或 `UpdateRequired`，不要求 manifest 可写。

## 验证

维护脚本与 tweak 测试：

```powershell
pwsh -NoProfile -File .\scripts\tests\Run-Tests.ps1
Push-Location .\codex-tweak
try { npm test }
finally { Pop-Location }
codexplusplus validate-tweak (Resolve-Path .\codex-tweak).Path
Push-Location .\claude-tweak
try { npm test }
finally { Pop-Location }
```

Unity 项目打开且 package 编译完成后，可检查该项目的 Named Pipe：

```powershell
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\Assets\Example.prefab
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\ProjectSettings\EditorBuildSettings.asset:8
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\Packages\manifest.json
```

成功响应包含 `"ok":true` 和 `"code":"opened"`。

## 发布流程

三个组件与总入口使用独立稳定版本。每个 workflow 都从对应仓库的 GitHub Actions 页面运行。发布总入口
`v0.4.0` 时按以下顺序操作。

1. 验证并发布 `unity-links-unity` 的 `v0.2.5`。
2. 验证并发布 `unity-links-codex` 的 `v0.2.3`。
3. 验证并发布 `unity-links-claude` 的 `v0.1.4`。
4. 将本仓库的三个 submodule 指针更新到上述已发布 commit。
5. 运行总入口集成测试，并从两个桌面宿主执行 Unity 链接 smoke check。
6. 从 `master` 运行本仓库的 `Release` workflow，输入 `0.4.0`。
7. 检查并手动发布生成的总入口 Draft Release。
8. 只使用已发布的 Codex 组件 commit 提交 Codex++ Tweak Store 审核；Claude 组件继续使用 junction 安装。

不要移动或复用发布标签。工作流重试时，如果所需标签已指向同一提交，可以继续使用；标签指向其他提交时会失败。
总入口 workflow 会读取每个组件自己的版本，并要求三个 submodule 都指向各自匹配的组件标签。它使用验证开始时解析到的
最新稳定版 Codex++ 检查 Codex tweak。更新检查只提供提示，并且只能看到已经发布的 Releases，因此 Draft Release
不会向用户提示更新。

## Unity Links 脚本退出码

- `0` 表示成功。使用 `-CheckOnly` 时，请查看输出状态以确认是否需要修改。
- `1` 表示输入、运行环境、校验或操作出错。
- `2` 表示 tweak junction 操作遇到了不安全的路径。

## 开源协议

本项目采用 [MIT License](LICENSE)。
