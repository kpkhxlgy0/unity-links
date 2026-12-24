[简体中文](README.zh-CN.md)

# Unity Asset Links

Open local file links from Codex Desktop or Claude Code Desktop responses in the matching Unity Editor when they point into a Unity project's
`Assets`, `ProjectSettings`, or `Packages` directory. `Assets` links use Unity's normal asset-opening behavior,
`ProjectSettings` links open Project Settings, and `Packages` links open Package Manager. Code links preserve line and
column information.

## Prerequisites

- Windows 10/11.
- The official Codex Desktop app, Claude Code Desktop, or both installed for the current Windows user.
- Claude++ 0.3.3 or newer for the included Claude Tweak 0.1.4 and current Claude Desktop file references.
- A Unity 2022.3 project.
- PowerShell 7, available as `pwsh`.
- Git, used to clone this repository.
- Node.js 24 or newer and npm for the Codex++ source installer.
- Internet access to clone the repository and download the dependencies for the Codex++ source installer.

Run Unity Links scripts from the Unity Links repository root. These scripts resolve files through `$PSScriptRoot`.

## Repository Location

This repository is the integration and installation entry point. It pins the independently published
[Codex++ tweak](https://github.com/kpkhxlgy0/unity-links-codex) at `codex-tweak/` and
[Claude++ tweak](https://github.com/kpkhxlgy0/unity-links-claude) at `claude-tweak/`, plus the shared
[Unity package](https://github.com/kpkhxlgy0/unity-links-unity) at `unity-package/` through Git submodules. Keep the
checkout after local installation; do not treat it as a temporary installer that can be deleted.

The component submodules use GitHub SSH URLs. Configure a working GitHub SSH key before cloning with
`--recurse-submodules` or initializing an existing checkout.

### Inside a Unity Project

This layout is convenient when the repository primarily serves one project and you want to omit `-UnityProject`.
Place the repository below the Unity project root but outside `Assets`:

```powershell
$unityProject = "D:\Projects\ExampleUnityProject"
New-Item -ItemType Directory -Path (Join-Path $unityProject "Tools") -Force | Out-Null
git clone --recurse-submodules `
    https://github.com/kpkhxlgy0/unity-links.git `
    (Join-Path $unityProject "Tools/unity-links")
Set-Location (Join-Path $unityProject "Tools/unity-links")
```

`Install-UnityPackage.ps1` searches upward from the repository for the nearest project root containing `Assets`,
`Packages/manifest.json`, and `ProjectSettings/ProjectVersion.txt`. If it cannot find one, it reports an error instead
of creating or guessing a Unity project.

### Outside Unity Projects

This layout is convenient when one stable repository serves multiple Unity projects. Pass each project path
explicitly:

```powershell
New-Item -ItemType Directory -Path D:\Tools -Force | Out-Null
git clone --recurse-submodules https://github.com/kpkhxlgy0/unity-links.git D:\Tools\unity-links
Set-Location D:\Tools\unity-links
pwsh -NoProfile -File .\Install-UnityPackage.ps1 -UnityProject D:\Projects\ExampleUnityProject
```

Each Desktop host only needs its own ++ runtime and tweak junction once per Windows user. Both hosts share the same
Unity package, installed separately in every Unity project that needs link handling.

### Existing Clones

After pulling the repository split, initialize the pinned components before running any installer:

```powershell
git pull --ff-only
git submodule update --init --recursive
```

The paths remain `codex-tweak/`, `claude-tweak/`, and `unity-package/`, so existing junctions and Unity `file:`
dependencies stay valid after submodule initialization. Maintenance scripts report the exact initialization command
when a component is missing; they never fetch or modify Git state automatically.

### Direct Component Installation

Codex++ Store users install only `unity-links-codex`. The Claude++ component is currently installed through the
umbrella junction rather than the Tweak Store. Unity Package Manager users install only `unity-links-unity`; the
current stable tagged Git URL is:

```text
https://github.com/kpkhxlgy0/unity-links-unity.git#v0.2.5
```

Use this umbrella checkout when you need the Windows tweak junction scripts, local `file:` dependency, integration
tests, or development against the exact component set.

## First-Time Setup

For Codex Desktop, download and extract the source archive or check out the tag for the
[latest stable Codex++ release](https://github.com/kpkhxlgy0/codex-plusplus/releases/latest).
Close Codex Desktop and run the official installer from the Codex++ source root.

```powershell
pwsh -NoProfile -File .\install.ps1
```

After the installer succeeds, return to the Unity Links repository root and create the Codex tweak junction.

```powershell
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1
```

For Claude Code Desktop, install Claude++ from its official Windows release with the bundled `install.ps1`.
Return to the Unity Links repository root and create the Claude tweak junction.

```powershell
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1
```

Restart the host whose junction changed. Codex and Claude junctions are independent and can coexist.

Next, install the package in the current Unity project. Omit the parameter when the repository is located inside that
project:

```powershell
pwsh -NoProfile -File .\Install-UnityPackage.ps1 -CheckOnly
pwsh -NoProfile -File .\Install-UnityPackage.ps1
```

When the repository is outside the project, or when installing into another project, pass the explicit path to both
commands:

```powershell
pwsh -NoProfile -File .\Install-UnityPackage.ps1 `
    -UnityProject D:\Projects\AnotherUnityProject -CheckOnly
pwsh -NoProfile -File .\Install-UnityPackage.ps1 `
    -UnityProject D:\Projects\AnotherUnityProject
```

Open the target Unity project, wait for package compilation to finish, and confirm that the Console contains no
compilation errors from this package. For a Microsoft Store installation, launch `Codex++` from the Start menu
and keep the original Store app registered. The shortcut uses the package identity to launch the managed mirror.

## Routine Maintenance

### After a Codex Desktop Update

After Codex Desktop updates, close the app and use the official Codex++ repair command to restore the patch and
refresh the launcher.

```powershell
codexplusplus repair
```

After a successful Microsoft Store install or repair, Codex++ automatically cleans up unused older mirrors of the
same package family and architecture. It keeps the current mirror and any mirrors that are still running.
See the [Codex++ Windows Store documentation](https://github.com/kpkhxlgy0/codex-plusplus#where-files-live).

### Moving the Repository

After moving the repository, the old junction and relative `file:` paths in Unity manifests do not update
automatically. Keep the old directory until all of these steps succeed:

1. Run `Inject-CodexPlusPlus.ps1` from the new directory if Codex uses this repository.
2. Run `Inject-ClaudePlusPlus.ps1` from the new directory if Claude uses this repository.
3. Run `Install-UnityPackage.ps1` again for every affected Unity project; pass `-UnityProject` when the repository is
   outside that project.
4. Open those projects and wait for Unity to resolve the package again. Delete the old directory only after confirming
   that everything works.

### Managing Only the Unity Links Tweak Junction

`Inject-CodexPlusPlus.ps1` creates or repairs this repository's tweak junction. Run it after the first successful
Codex++ install, or when the junction is missing or points at an old repository location.

```powershell
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-CodexPlusPlus.ps1
```

To remove only that junction:

```powershell
pwsh -NoProfile -File .\Uninject-CodexPlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Uninject-CodexPlusPlus.ps1
```

A real directory or unsupported link at the tweak path produces an `UnsafeLink` error. Restart Codex after changing
the junction so the tweak is loaded or unloaded.

Claude uses the same junction-only workflow under its own runtime root:

```powershell
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Inject-ClaudePlusPlus.ps1
pwsh -NoProfile -File .\Uninject-ClaudePlusPlus.ps1 -CheckOnly
pwsh -NoProfile -File .\Uninject-ClaudePlusPlus.ps1
```

These scripts manage only `%APPDATA%\claude-plusplus\tweaks\com.kpk.unity-asset-links`; they do not call Claude++
installation, control Claude processes, or change the Codex junction. Restart Claude after a Claude junction change.

Removing the Unity package is independent of removing the tweak junction. To remove the package, delete the
`com.kpk.codex-unity-link` entry from the target project's manifest and let Unity resolve packages again.

## Unity Manifest Updates

`Install-UnityPackage.ps1` only inserts or updates `com.kpk.codex-unity-link` in `Packages/manifest.json` and generates
a `file:` path relative to the target project's `Packages` directory. It does not write `Packages/packages-lock.json`;
Unity continues to maintain that file.

If the manifest has the ReadOnly attribute, the script does not clear it automatically. When version control manages
the file, use that system's checkout workflow to make it writable; otherwise, you can clear ReadOnly yourself. A
Windows ACL denial is reported as a separate error. If writing or post-write validation fails, the script restores the
original bytes. `-CheckOnly` only reads and reports `Current` or `UpdateRequired`, so it does not require a writable
manifest.

## Verification

Run the maintenance-script and tweak tests:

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

After the Unity project is open and the package has compiled, you can check that project's Named Pipe:

```powershell
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\Assets\Example.prefab
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\ProjectSettings\EditorBuildSettings.asset:8
node .\codex-tweak\scripts\send-open.js `
    D:\Projects\ExampleUnityProject\Packages\manifest.json
```

A successful response contains `"ok":true` and `"code":"opened"`.

## Release Process

The three components and umbrella use independent stable versions. Run each named workflow from its repository's
GitHub Actions page. Follow these steps for the `v0.4.0` umbrella release.

1. Validate and publish `unity-links-unity` at `v0.2.5`.
2. Validate and publish `unity-links-codex` at `v0.2.3`.
3. Validate and publish `unity-links-claude` at `v0.1.4`.
4. Update this repository's three submodule pointers to those released commits.
5. Run the umbrella integration tests and Unity link smoke checks from both Desktop hosts.
6. Run this repository's `Release` workflow from `master` with `0.4.0`.
7. Review and manually publish the generated umbrella Draft Release.
8. Submit only the released Codex component commit for Codex++ Tweak Store review; the Claude component remains a
   junction install.

Never move or reuse a release tag. If a workflow retry finds the requested tag at the same commit, it may reuse that
tag; a tag pointing elsewhere is an error. The umbrella workflow reads each component's own version and requires all
three submodules to point to their matching component tags. It validates the Codex tweak against the latest stable
Codex++ release resolved at the start of that validation. Update checks are advisory and only see published
Releases, so a Draft Release does not notify users of an update.

## Unity Links Script Exit Codes

- `0` indicates success. With `-CheckOnly`, read the reported state to see whether changes are needed.
- `1` indicates an input, prerequisite, validation, or operation error.
- `2` indicates that a tweak junction operation encountered an unsafe path.

## License

This project is licensed under the [MIT License](LICENSE).
