$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "TestHarness.ps1")
$scriptsRoot = Split-Path $PSScriptRoot -Parent
foreach ($moduleName in @(
        "UnityLinkCommon.psm1",
        "UnityPackageMaintenance.psm1",
        "CodexTweakLink.psm1"))
{
    Import-Module (Join-Path $scriptsRoot $moduleName) -Force
}

function Unity-Project-TestCase
{
    param([string] $Name, [scriptblock] $Body)

    if ($env:UNITY_LINKS_SKIP_UNITY_PROJECT_TESTS -eq "1")
    {
        Skip-TestCase -Name $Name -Reason "Requires unity-links to be located inside a real Unity project."
        return
    }
    Test-Case -Name $Name -Body $Body
}

function ConvertFrom-SimpleYamlScalar
{
    param([Parameter(Mandatory)] [string] $Value)

    $trimmed = $Value.Trim()
    if ($trimmed -match '^(["''])(.*)\1$') { return $Matches[2] }
    return $trimmed
}

function Get-YamlStructuralLines
{
    param([Parameter(Mandatory)] [string] $Workflow)

    $lines = @()
    $blockScalarIndent = -1
    foreach ($rawLine in @($Workflow -split '\r?\n'))
    {
        $trimmed = $rawLine.Trim()
        $currentIndent = $rawLine.Length - $rawLine.TrimStart().Length
        if ($blockScalarIndent -ge 0)
        {
            if (!$trimmed -or $currentIndent -gt $blockScalarIndent) { continue }
            $blockScalarIndent = -1
        }
        if (!$trimmed -or $trimmed.StartsWith("#")) { continue }

        $lines += [pscustomobject] @{
            Indent = $currentIndent
            Trimmed = $trimmed
        }
        if ($trimmed -match ':\s*[|>](?:[+-][1-9]?|[1-9][+-]?)?\s*(?:#.*)?$')
        {
            $blockScalarIndent = $currentIndent
        }
    }
    return $lines
}

function Get-GitHubActionsCheckoutSteps
{
    param([Parameter(Mandatory)] [string] $Workflow)

    $lines = @(Get-YamlStructuralLines -Workflow $Workflow)
    $steps = @()
    $mappingPath = [System.Collections.Generic.List[object]]::new()
    for ($start = 0; $start -lt $lines.Count; $start++)
    {
        $line = $lines[$start]
        while ($mappingPath.Count -gt 0 -and
            $mappingPath[$mappingPath.Count - 1].Indent -ge $line.Indent)
        {
            $mappingPath.RemoveAt($mappingPath.Count - 1)
        }

        $nameMatch = [regex]::Match($line.Trimmed, '^-\s+name:\s*(.+?)\s*$')
        $path = @($mappingPath | ForEach-Object { $_.Key })
        $isJobStep = $path.Count -eq 3 -and $path[0] -ceq "jobs" -and $path[2] -ceq "steps"
        if ($nameMatch.Success -and $isJobStep)
        {
            $stepIndent = $line.Indent
            $stepLines = @()
            for ($cursor = $start + 1; $cursor -lt $lines.Count; $cursor++)
            {
                if ($lines[$cursor].Indent -le $stepIndent) { break }
                $stepLines += $lines[$cursor]
            }

            $stepName = ConvertFrom-SimpleYamlScalar $nameMatch.Groups[1].Value
            $uses = ""
            $with = @{}
            if ($stepLines.Count -gt 0)
            {
                $directIndent = ($stepLines | Measure-Object -Property Indent -Minimum).Minimum
                $withIndex = -1
                for ($index = 0; $index -lt $stepLines.Count; $index++)
                {
                    $child = $stepLines[$index]
                    if ($child.Indent -ne $directIndent) { continue }
                    if ($child.Trimmed -ceq "with:") { $withIndex = $index }
                    if ($child.Trimmed -match '^uses:\s*(\S+)$')
                    {
                        $uses = ConvertFrom-SimpleYamlScalar $Matches[1]
                    }
                }

                if ($withIndex -ge 0)
                {
                    $withLines = @()
                    for ($index = $withIndex + 1; $index -lt $stepLines.Count; $index++)
                    {
                        if ($stepLines[$index].Indent -le $directIndent) { break }
                        $withLines += $stepLines[$index]
                    }
                    if ($withLines.Count -gt 0)
                    {
                        $withChildIndent = ($withLines | Measure-Object -Property Indent -Minimum).Minimum
                        foreach ($child in $withLines)
                        {
                            if ($child.Indent -ne $withChildIndent -or
                                $child.Trimmed -notmatch '^([A-Za-z0-9_-]+):\s*(.*?)\s*$') { continue }
                            $with[$Matches[1]] = ConvertFrom-SimpleYamlScalar $Matches[2]
                        }
                    }
                }
            }

            if ($uses.StartsWith("actions/checkout@"))
            {
                $steps += [pscustomobject] @{
                    Name = $stepName
                    Uses = $uses
                    With = $with
                }
            }
        }

        if ($line.Trimmed -match '^([^:#][^:]*):\s*$')
        {
            $mappingPath.Add([pscustomobject] @{
                    Indent = $line.Indent
                    Key = ConvertFrom-SimpleYamlScalar $Matches[1]
                })
        }
    }
    return $steps
}

function Assert-CodexPlusPlusReleaseCheckout
{
    param(
        [Parameter(Mandatory)] [string] $Workflow,
        [Parameter(Mandatory)] [string] $Label)

    $matches = @(Get-GitHubActionsCheckoutSteps -Workflow $Workflow |
            Where-Object { $_.Name -ceq "Check out latest stable Codex++" })
    Assert-Equal 1 $matches.Count "$Label must contain exactly one latest stable Codex++ checkout."
    Assert-Equal "kpkhxlgy0/codex-plusplus" $matches[0].With.repository `
        "$Label has the wrong checkout repository."
    Assert-Equal '${{ steps.codex-plusplus-release.outputs.commit }}' $matches[0].With.ref `
        "$Label has the wrong checkout ref."
}

Test-Case "repository layout follows its supplied root" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) "moved-unity-links"
    $layout = Get-UnityLinkRepositoryLayout -RepositoryRoot $root
    Assert-Equal (Join-Path $root "codex-tweak") $layout.TweakRoot
    Assert-Equal (Join-Path $root "claude-tweak") $layout.ClaudeTweakRoot
    Assert-Equal (Join-Path $root "claude-tweak/manifest.json") $layout.ClaudeTweakManifest
    Assert-Equal (Join-Path $root "unity-package") $layout.PackageRoot
}

Test-Case "accepts initialized component manifests" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        New-Item -ItemType Directory -Path (Join-Path $root "codex-tweak"),
            (Join-Path $root "claude-tweak"),
            (Join-Path $root "unity-package") -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $root "codex-tweak/manifest.json"), "{}")
        [System.IO.File]::WriteAllText((Join-Path $root "claude-tweak/manifest.json"), "{}")
        [System.IO.File]::WriteAllText((Join-Path $root "unity-package/package.json"), "{}")
        $layout = Get-UnityLinkRepositoryLayout -RepositoryRoot $root
        Assert-UnityLinkComponentInitialized -Layout $layout -Component CodexTweak
        Assert-UnityLinkComponentInitialized -Layout $layout -Component ClaudeTweak
        Assert-UnityLinkComponentInitialized -Layout $layout -Component UnityPackage
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "reports the exact command for an uninitialized component" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $layout = Get-UnityLinkRepositoryLayout -RepositoryRoot $root
        $commandPattern = [regex]::Escape(
            "git -C `"$root`" submodule update --init --recursive")
        Assert-Throws {
            Assert-UnityLinkComponentInitialized -Layout $layout -Component CodexTweak
        } $commandPattern
        Assert-Throws {
            Assert-UnityLinkComponentInitialized -Layout $layout -Component ClaudeTweak
        } $commandPattern
        Assert-Throws {
            Assert-UnityLinkComponentInitialized -Layout $layout -Component UnityPackage
        } $commandPattern
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "Unity receiver dispatches AnimationClip assets without changing generic fallbacks" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $receiverPath = Join-Path $repositoryRoot "unity-package/Editor/UnityAssetLinkReceiver.cs"
    $receiver = Get-Content -LiteralPath $receiverPath -Raw

    Assert-True ($receiver.Contains("opened = OpenAsset(asset, request.line, request.column)"))
    Assert-True ($receiver.Contains("if (asset is AnimationClip clip)"))
    Assert-True ($receiver.Contains("if (line <= 0) return AssetDatabase.OpenAsset(asset)"))
    Assert-True ($receiver.Contains("if (column <= 0) return AssetDatabase.OpenAsset(asset, line)"))
    Assert-True ($receiver.Contains("return AssetDatabase.OpenAsset(asset, line, column)"))
    Assert-True ($receiver.Contains("Selection.activeObject = clip"))
    Assert-True ($receiver.Contains("EditorGUIUtility.PingObject(clip)"))
    Assert-True ($receiver.Contains("window.animationClip = clip"))
    Assert-True ($receiver.Contains("return window.animationClip == clip"))
}

Test-Case "maintainer checks stay project-neutral and avoid temporary Unity projects" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $projectName = "sg" + "proj"
    $legacyLayout = "File" + "Packages"
    $files = @(
        (Join-Path $repositoryRoot "codex-tweak/test/index.test.js"),
        (Join-Path $repositoryRoot "claude-tweak/test/index.test.js"),
        (Join-Path $repositoryRoot "scripts/tests/UnityLinkMaintenance.Tests.ps1"),
        (Join-Path $repositoryRoot ".github/workflows/release.yml"),
        (Join-Path $repositoryRoot "scripts/release/validate-release.mjs"),
        (Join-Path $repositoryRoot "scripts/release/validate-release.test.mjs"),
        (Join-Path $repositoryRoot "scripts/tests/UninjectCheckOnly.Integration.ps1"),
        (Join-Path $repositoryRoot "docs/design.md"),
        (Join-Path $repositoryRoot "README.md"),
        (Join-Path $repositoryRoot "README.zh-CN.md"))

    foreach ($file in $files)
    {
        $text = Get-Content -LiteralPath $file -Raw
        Assert-True (!$text.Contains($projectName)) "Project-specific name found in $file."
        Assert-True (!$text.Contains($legacyLayout)) "Legacy repository layout found in $file."
    }

    $nodeTest = Get-Content -LiteralPath $files[0] -Raw
    Assert-True (!$nodeTest.Contains("mkdtemp" + "Sync")) "Node tests must use an in-memory filesystem."

    $powerShellTest = Get-Content -LiteralPath $files[1] -Raw
    $temporaryAssetsMarker = 'Join-Path $root "' + 'Assets"'
    Assert-True (!$powerShellTest.Contains($temporaryAssetsMarker)) `
        "PowerShell tests must not assemble a temporary Unity project."
}

Test-Case "Unity installer delegates transactional writes without version-control probing" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $installerText = Get-Content -LiteralPath (Join-Path $repositoryRoot "Install-UnityPackage.ps1") -Raw
    $directTextWrite = "[System.IO.File]::WriteAll" + "Text(`$manifestPath"
    $directByteWrite = "[System.IO.File]::WriteAll" + "Bytes(`$manifestPath"
    $perforceName = "Per" + "force"
    $p4Command = "p" + "4 "

    Assert-True ($installerText.Contains("Set-UnityManifestTextSafely"))
    Assert-True (!$installerText.Contains($directTextWrite))
    Assert-True (!$installerText.Contains($directByteWrite))
    Assert-True (!$installerText.Contains($perforceName))
    Assert-True (!$installerText.Contains($p4Command))
}

Test-Case "bilingual READMEs cover project-neutral first install and relocation" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $englishReadme = Get-Content -LiteralPath (Join-Path $repositoryRoot "README.md") -Raw
    $chineseReadme = Get-Content -LiteralPath (Join-Path $repositoryRoot "README.zh-CN.md") -Raw
    $legacyLayout = "File" + "Packages"
    $sharedText = @(
        "https://github.com/kpkhxlgy0/unity-links.git",
        "PowerShell 7",
        "Node.js 24",
        "https://github.com/kpkhxlgy0/codex-plusplus/releases/latest",
        'pwsh -NoProfile -File .\install.ps1',
        "Inject-CodexPlusPlus.ps1",
        "Uninject-CodexPlusPlus.ps1",
        "npm",
        'New-Item -ItemType Directory -Path (Join-Path $unityProject "Tools")',
        "New-Item -ItemType Directory -Path D:\Tools",
        "-UnityProject")
    $requiredEnglishText = @(
        "[简体中文](README.zh-CN.md)",
        "Claude++",
        "latest stable Codex++ release",
        "claude-tweak",
        "Inject-ClaudePlusPlus.ps1",
        "Uninject-ClaudePlusPlus.ps1",
        "Start menu",
        "Moving the Repository",
        "wait for package compilation to finish")
    $requiredChineseText = @(
        "[English](README.md)",
        "Claude++",
        "最新稳定版 Codex++",
        "claude-tweak",
        "Inject-ClaudePlusPlus.ps1",
        "Uninject-ClaudePlusPlus.ps1",
        "开始菜单",
        "移动仓库",
        "等待 Unity 完成 package 编译")

    foreach ($text in $sharedText)
    {
        Assert-True ($englishReadme.Contains($text)) "English README is missing: $text"
        Assert-True ($chineseReadme.Contains($text)) "Chinese README is missing: $text"
    }
    foreach ($text in $requiredEnglishText) { Assert-True ($englishReadme.Contains($text)) "English README is missing: $text" }
    foreach ($text in $requiredChineseText) { Assert-True ($chineseReadme.Contains($text)) "Chinese README is missing: $text" }
    Assert-True (!$englishReadme.Contains($legacyLayout))
    Assert-True (!$chineseReadme.Contains($legacyLayout))
}

Test-Case "MIT license and bilingual release documentation are complete" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $license = Get-Content -LiteralPath (Join-Path $repositoryRoot "LICENSE") -Raw
    $tweakManifest = Get-Content -LiteralPath (Join-Path $repositoryRoot "codex-tweak/manifest.json") -Raw |
        ConvertFrom-Json
    $tweakPackage = Get-Content -LiteralPath (Join-Path $repositoryRoot "codex-tweak/package.json") -Raw |
        ConvertFrom-Json
    $claudeManifest = Get-Content -LiteralPath (Join-Path $repositoryRoot "claude-tweak/manifest.json") -Raw |
        ConvertFrom-Json
    $claudePackage = Get-Content -LiteralPath (Join-Path $repositoryRoot "claude-tweak/package.json") -Raw |
        ConvertFrom-Json
    $unityPackage = Get-Content -LiteralPath (Join-Path $repositoryRoot "unity-package/package.json") -Raw |
        ConvertFrom-Json
    $englishReadme = Get-Content -LiteralPath (Join-Path $repositoryRoot "README.md") -Raw
    $chineseReadme = Get-Content -LiteralPath (Join-Path $repositoryRoot "README.zh-CN.md") -Raw

    Assert-True ($license.Contains("MIT License"))
    Assert-True ($license.Contains("Copyright (c) 2026 KPK"))
    Assert-Equal "MIT" $tweakPackage.license
    Assert-Equal "MIT" $claudePackage.license
    Assert-Equal "MIT" $unityPackage.license
    Assert-Equal "kpkhxlgy0/unity-links-codex" $tweakManifest.githubRepo
    Assert-Equal "0.2.3" $tweakManifest.version
    Assert-Equal "0.2.3" $tweakPackage.version
    Assert-Equal "kpkhxlgy0/unity-links-claude" $claudeManifest.githubRepo
    Assert-Equal "0.1.4" $claudeManifest.version
    Assert-Equal "0.1.4" $claudePackage.version
    Assert-Equal "0.3.3" $claudeManifest.minRuntime
    Assert-Equal "both" $claudeManifest.scope
    Assert-Equal "index.js" $claudeManifest.main
    Assert-Equal '["ipc","filesystem","claude-sessions"]' `
        ($claudeManifest.permissions | ConvertTo-Json -Compress)
    Assert-Equal "0.2.5" $unityPackage.version
    Assert-Equal "https://github.com/kpkhxlgy0/unity-links-unity/blob/master/LICENSE" `
        $unityPackage.licensesUrl

    $requiredEnglish = @("## Release Process", "Actions", "Draft Release", "## License", "[MIT License](LICENSE)")
    $requiredChinese = @("## 发布流程", "Actions", "Draft Release", "## 开源协议", "[MIT License](LICENSE)")
    foreach ($text in $requiredEnglish)
    {
        Assert-True ($englishReadme.Contains($text)) "English README is missing: $text"
    }
    foreach ($text in $requiredChinese)
    {
        Assert-True ($chineseReadme.Contains($text)) "Chinese README is missing: $text"
    }
}

Test-Case "pins all component repositories with SSH submodule URLs" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $gitmodules = Get-Content -LiteralPath (Join-Path $repositoryRoot ".gitmodules") -Raw
    $required = @(
        '[submodule "codex-tweak"]',
        "path = codex-tweak",
        "url = git@github.com:kpkhxlgy0/unity-links-codex.git",
        '[submodule "claude-tweak"]',
        "path = claude-tweak",
        "url = git@github.com:kpkhxlgy0/unity-links-claude.git",
        '[submodule "unity-package"]',
        "path = unity-package",
        "url = git@github.com:kpkhxlgy0/unity-links-unity.git")
    foreach ($text in $required)
    {
        Assert-True ($gitmodules.Contains($text)) ".gitmodules is missing: $text"
    }
}

Test-Case "release workflow is manual guarded and draft-only" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $workflow = Get-Content -LiteralPath (Join-Path $repositoryRoot ".github/workflows/release.yml") -Raw
    $required = @(
        "workflow_dispatch:",
        "contents: write",
        "windows-latest",
        "actions/checkout@v6",
        "submodules: recursive",
        "actions/setup-node@v6",
        'node-version: "24"',
        "package-manager-cache: false",
        'UNITY_LINKS_SKIP_UNITY_PROJECT_TESTS: "1"',
        "refs/heads/master",
        "scripts/release/validate-release.mjs",
        "scripts/tests/Run-Tests.ps1",
        "codex-tweak/test/index.test.js",
        "npm test --prefix ./claude-tweak",
        "scripts/compatibility/validate-claudeplusplus.mjs",
        "8311e3e11b6f45ac6c4d95ea6390547ef621642a",
        "npm run build --workspace @claude-plusplus/runtime",
        '@{ Path = "codex-tweak"; Version =',
        '@{ Path = "claude-tweak"; Version =',
        '@{ Path = "unity-package"; Version =',
        'git -C $path -c ''url.https://github.com/.insteadOf=git@github.com:'' fetch --tags origin',
        "scripts/release/validate-release.test.mjs",
        "npm run build --workspace codex-plusplus",
        "gh release create",
        "--verify-tag",
        "--draft",
        "--generate-notes")
    foreach ($text in $required)
    {
        Assert-True ($workflow.Contains($text)) "Release workflow is missing: $text"
    }
    Assert-True (!$workflow.Contains("--draft=false"))
    Assert-True (!$workflow.Contains("actions/checkout@v4"))
    Assert-True (!$workflow.Contains("actions/setup-node@v4"))
    Assert-True (!$workflow.Contains("git fetch --force"))
    Assert-True (!$workflow.Contains("pull_request:"))
    Assert-True (!$workflow.Contains("--json tagName,url"))
}

Test-Case "only a separate release job can write after read-only validation on master" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $workflow = Get-Content -LiteralPath (Join-Path $repositoryRoot ".github/workflows/release.yml") -Raw
    $structure = (Get-YamlStructuralLines $workflow | ForEach-Object { " " * $_.Indent + $_.Trimmed }) -join "`n"
    $jobs = $structure -csplit '(?m)^  (?:validate|release):$'
    Assert-Equal 3 $jobs.Count
    Assert-True ($structure -cmatch '(?m)^jobs:\n  validate:$')
    $validation = $jobs[1]
    $release = $jobs[2]
    Assert-True ($validation -cmatch '(?m)^    permissions:\n      contents: read$')
    Assert-True (!$validation.Contains(": write"))
    Assert-True ($release -cmatch '(?m)^    needs: validate$')
    Assert-True ($release -cmatch "(?m)^    if: github\.ref == 'refs/heads/master'$")
    Assert-True ($release -cmatch '(?m)^    permissions:\n      contents: write$')
    Assert-Equal 1 ([regex]::Matches($structure, '(?m)^ +contents: write$').Count)

    $checks = @(Get-GitHubActionsCheckoutSteps "jobs:`n  validate:$validation")
    Assert-Equal 3 $checks.Count
    foreach ($step in $checks) { Assert-Equal "false" $step.With["persist-credentials"] $step.Name }
    Assert-Equal '${{ github.sha }}' $checks[0].With["ref"]
    Assert-Equal "recursive" $checks[0].With["submodules"]
    Assert-True ($validation.Contains("- name: Verify component release tags"))
    Assert-True ($validation.Contains("- name: Validate tweak with Codex++"))
    Assert-True ($validation.Contains("- name: Validate tweak with Claude++"))

    $checkout = @(Get-GitHubActionsCheckoutSteps "jobs:`n  release:$release")
    Assert-Equal 1 $checkout.Count
    Assert-Equal '${{ github.sha }}' $checkout[0].With["ref"]
    Assert-True (!$checkout[0].With.ContainsKey("repository"))
    Assert-True (!$checkout[0].With.ContainsKey("submodules"))
    $steps = @($release -split "`n" | Where-Object { $_ -cmatch '^      - name: ' })
    Assert-Equal 3 $steps.Count
    Assert-Equal "      - name: Create or reuse release tag" $steps[1]
    Assert-Equal "      - name: Create Draft Release" $steps[2]
}

Test-Case "release workflow checks out the exact commit resolved for the latest stable Codex++ release" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $workflowPath = ".github/workflows/release.yml"
    $workflow = Get-Content -LiteralPath (Join-Path $repositoryRoot $workflowPath) -Raw
    Assert-CodexPlusPlusReleaseCheckout -Workflow $workflow -Label $workflowPath
    Assert-True ($workflow.Contains('id: codex-plusplus-release'))
    Assert-True ($workflow.Contains('Import-Module ./scripts/release/CodexPlusPlusRelease.psm1'))
    Assert-True ($workflow.Contains('$release = Get-CodexPlusPlusLatestRelease'))
    Assert-True ($workflow.Contains('"commit=$($release.Commit)" >> $env:GITHUB_OUTPUT'))
}

Test-Case "component validation workflows use the same immutable Codex++ source" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $refs = foreach ($workflowName in @("ci", "release"))
    {
        $path = Join-Path $repositoryRoot "codex-tweak/.github/workflows/$workflowName.yml"
        $workflow = Get-Content -LiteralPath $path -Raw
        $checkouts = @(Get-GitHubActionsCheckoutSteps -Workflow $workflow |
                Where-Object { $_.With['repository'] -ceq "kpkhxlgy0/codex-plusplus" })
        Assert-Equal 1 $checkouts.Count "$workflowName must validate against the canonical Codex++ repository."
        Assert-True ($checkouts[0].With.ref -cmatch '^[a-f0-9]{40}$') "$workflowName requires an immutable ref."
        $checkouts[0].With.ref
    }
    Assert-Equal $refs[0] $refs[1]
}

Test-Case "workflow checkout validation ignores canonical decoys" {
    $expectedRepository = "kpkhxlgy0/codex-plusplus"
    $expectedRef = '${{ steps.codex-plusplus-release.outputs.commit }}'
    foreach ($case in @(
            [pscustomobject] @{
                Repository = "example/wrong"
                Ref = $expectedRef
                Error = "wrong checkout repository"
            },
            [pscustomobject] @{
                Repository = $expectedRepository
                Ref = "wrong-ref"
                Error = "wrong checkout ref"
            }))
    {
        $workflow = @"
jobs:
  validate:
    steps:
      - name: Check out latest stable Codex++
        uses: actions/checkout@v6
        with:
          repository: $($case.Repository)
          ref: $($case.Ref)
      - name: Unrelated decoy
        env:
          repository: $expectedRepository
          ref: $expectedRef
        run: echo decoy
# repository: $expectedRepository
# ref: $expectedRef
"@
        Assert-Throws {
            Assert-CodexPlusPlusReleaseCheckout -Workflow $workflow -Label "decoy"
        } $case.Error
    }
}

Test-Case "workflow checkout validation ignores sparse-checkout block scalar decoys" {
    $expectedRepository = "kpkhxlgy0/codex-plusplus"
    $expectedRef = '${{ steps.codex-plusplus-release.outputs.commit }}'
    foreach ($indicator in @("|", ">-", "|2+"))
    {
        foreach ($case in @(
                [pscustomobject] @{
                    Repository = "example/wrong"
                    Ref = $expectedRef
                    Error = "wrong checkout repository"
                },
                [pscustomobject] @{
                    Repository = $expectedRepository
                    Ref = "wrong-ref"
                    Error = "wrong checkout ref"
                }))
        {
            $workflow = @"
jobs:
  validate:
    steps:
      - name: Check out latest stable Codex++
        uses: actions/checkout@v6
        with:
          repository: $($case.Repository)
          ref: $($case.Ref)
          sparse-checkout: $indicator
            repository: $expectedRepository
            ref: $expectedRef
"@
            Assert-Throws {
                Assert-CodexPlusPlusReleaseCheckout -Workflow $workflow -Label "block decoy"
            } $case.Error
        }
    }
}

Test-Case "workflow checkout validation ignores fake steps inside run block scalars" {
    $expectedRepository = "kpkhxlgy0/codex-plusplus"
    $expectedRef = '${{ steps.codex-plusplus-release.outputs.commit }}'
    $workflow = @"
jobs:
  validate:
    steps:
      - name: Unrelated script
        shell: pwsh
        run: |
          Write-Output decoy
          - name: Check out latest stable Codex++
            uses: actions/checkout@v6
            with:
              repository: $expectedRepository
              ref: $expectedRef
"@
    Assert-Throws {
        Assert-CodexPlusPlusReleaseCheckout -Workflow $workflow -Label "run block decoy"
    } 'must contain exactly one latest stable Codex\+\+ checkout'
}

Test-Case "test harness reports intentionally skipped Unity project integration" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $harness = Get-Content -LiteralPath (Join-Path $repositoryRoot "scripts/tests/TestHarness.ps1") -Raw
    $maintenanceTests = Get-Content `
        -LiteralPath (Join-Path $repositoryRoot "scripts/tests/UnityLinkMaintenance.Tests.ps1") -Raw

    Assert-True ($harness.Contains("function Skip-TestCase"))
    Assert-True ($harness.Contains('$script:SkippedCount'))
    Assert-True ($maintenanceTests.Contains("function Unity-Project-TestCase"))
    Assert-True ($maintenanceTests.Contains("UNITY_LINKS_SKIP_UNITY_PROJECT_TESTS"))
}

Test-Case "finds the nearest matching ancestor without filesystem fixtures" {
    $expected = "D:\Samples\ExampleUnityProject"
    $actual = Find-UnityProjectRoot `
        -StartPath "$expected\Tools\unity-links\scripts\tests" `
        -ProjectRootTest {
            param($candidate)
            return Test-PathEqual $candidate $expected
        }

    Assert-Equal $expected $actual
}

Unity-Project-TestCase "finds the real Unity project above the current repository" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $projectRoot = Find-UnityProjectRoot -StartPath $repositoryRoot

    Assert-True (Test-UnityProjectRoot $projectRoot)
    Assert-True ((Resolve-NormalizedPath $repositoryRoot).StartsWith(
            (Resolve-NormalizedPath $projectRoot),
            [System.StringComparison]::OrdinalIgnoreCase))
}

Test-Case "computes the final portable package value" {
    $project = "D:\Projects\ExampleUnityProject"
    $package = "D:\Projects\ExampleUnityProject\Tools\unity-links\unity-package"
    Assert-Equal "file:../Tools/unity-links/unity-package" `
        (Get-UnityPackageManifestValue -UnityProjectRoot $project -PackageRoot $package)
}

Test-Case "rejects a directory without every Unity marker" {
    Assert-Throws {
        Find-UnityProjectRoot `
            -StartPath "D:\Samples\NotAUnityProject\Tools\unity-links" `
            -ProjectRootTest { return $false }
    } "Unity project"
}

Test-Case "updates only the dependency value and preserves CRLF" {
    $crlf = [string] ([char] 13) + [char] 10
    $before = '{' + $crlf +
        '  "name": "keep",' + $crlf +
        '  "dependencies": {' + $crlf +
        '    "a": "1",' + $crlf +
        '    "com.kpk.codex-unity-link": "file:old"' + $crlf +
        '  }' + $crlf +
        '}' + $crlf
    $expected = $before.Replace('"file:old"', '"file:../Tools/unity-links/unity-package"')
    $result = Update-UnityManifestText -Text $before -DependencyValue "file:../Tools/unity-links/unity-package"
    Assert-True $result.Changed
    Assert-Equal $expected $result.Text
}

Test-Case "inserts the dependency and preserves LF plus unrelated text" {
    $lf = [string] [char] 10
    $before = '{' + $lf +
        '  "name": "keep",' + $lf +
        '  "dependencies": {' + $lf +
        '    "a": "1"' + $lf +
        '  }' + $lf +
        '}' + $lf
    $expected = '{' + $lf +
        '  "name": "keep",' + $lf +
        '  "dependencies": {' + $lf +
        '    "a": "1",' + $lf +
        '    "com.kpk.codex-unity-link": "file:../pkg"' + $lf +
        '  }' + $lf +
        '}' + $lf
    $result = Update-UnityManifestText -Text $before -DependencyValue "file:../pkg"
    Assert-True $result.Changed
    Assert-Equal $expected $result.Text
}

Test-Case "returns the original manifest for an exact no-op" {
    $lf = [string] [char] 10
    $before = '{' + $lf +
        '  "dependencies": {' + $lf +
        '    "com.kpk.codex-unity-link": "file:../pkg"' + $lf +
        '  }' + $lf +
        '}' + $lf
    $result = Update-UnityManifestText -Text $before -DependencyValue "file:../pkg"
    Assert-True (!$result.Changed)
    Assert-Equal $before $result.Text
}

Test-Case "rejects invalid JSON before editing" {
    Assert-Throws {
        Update-UnityManifestText -Text '{"dependencies":{' -DependencyValue "file:../pkg"
    } "valid JSON"
}

Test-Case "reports a version-control-neutral ReadOnly manifest error without changing the file" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    $manifest = Join-Path $root "manifest.json"
    try
    {
        New-Item -ItemType Directory -Path $root | Out-Null
        $originalBytes = [System.Text.Encoding]::UTF8.GetBytes("original manifest")
        [System.IO.File]::WriteAllBytes($manifest, $originalBytes)
        [System.IO.File]::SetAttributes($manifest, [System.IO.FileAttributes]::ReadOnly)

        Assert-Throws {
            Set-UnityManifestTextSafely -ManifestPath $manifest -Text "updated manifest"
        } "read-only.*version-control checkout workflow.*clear the ReadOnly attribute"
        Assert-Equal ([Convert]::ToBase64String($originalBytes)) `
            ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($manifest)))
        Assert-True (([System.IO.File]::GetAttributes($manifest) -band [System.IO.FileAttributes]::ReadOnly) -ne 0)
    }
    finally
    {
        if (Test-Path -LiteralPath $manifest)
        {
            [System.IO.File]::SetAttributes($manifest, [System.IO.FileAttributes]::Normal)
        }
        if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
    }
}

Test-Case "reports ACL denial separately and restores original manifest bytes" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    $manifest = Join-Path $root "manifest.json"
    try
    {
        New-Item -ItemType Directory -Path $root | Out-Null
        $originalBytes = [System.Text.Encoding]::UTF8.GetBytes("original manifest")
        [System.IO.File]::WriteAllBytes($manifest, $originalBytes)
        $deniedWrite = {
            param($path, $text, $encoding)
            [System.IO.File]::WriteAllText($path, "partial", $encoding)
            throw [System.UnauthorizedAccessException]::new("Access denied by test.")
        }

        Assert-Throws {
            Set-UnityManifestTextSafely -ManifestPath $manifest -Text "updated manifest" `
                -WriteAction $deniedWrite
        } "permissions \(ACL\)"
        Assert-Equal ([Convert]::ToBase64String($originalBytes)) `
            ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($manifest)))
    }
    finally
    {
        if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
    }
}

Unity-Project-TestCase "Unity CheckOnly does not mutate the manifest" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $projectRoot = Find-UnityProjectRoot -StartPath $repositoryRoot
    $manifest = Join-Path $projectRoot "Packages/manifest.json"
    $before = (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
    $entryPoint = Join-Path $repositoryRoot "Install-UnityPackage.ps1"
    $pwshPath = (Get-Process -Id $PID).Path

    & $pwshPath -NoProfile -File $entryPoint -CheckOnly | Out-Null
    $entryPointExitCode = $LASTEXITCODE

    Assert-Equal 0 $entryPointExitCode
    Assert-Equal $before (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
}

Unity-Project-TestCase "Unity CheckOnly accepts an explicit real project path" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $projectRoot = Find-UnityProjectRoot -StartPath $repositoryRoot
    $manifest = Join-Path $projectRoot "Packages/manifest.json"
    $before = (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
    $entryPoint = Join-Path $repositoryRoot "Install-UnityPackage.ps1"
    $pwshPath = (Get-Process -Id $PID).Path

    & $pwshPath -NoProfile -File $entryPoint -UnityProject $projectRoot -CheckOnly | Out-Null
    $entryPointExitCode = $LASTEXITCODE

    Assert-Equal 0 $entryPointExitCode
    Assert-Equal $before (Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash
}

Test-Case "refuses to replace a real tweak directory" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $link = Join-Path $root "live/com.kpk.unity-asset-links"
        $target = Join-Path $root "source/codex-tweak"
        New-Item -ItemType Directory -Path $link, $target -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $target "manifest.json"), '{}')
        $state = Get-TweakLinkState -LinkPath $link -ExpectedTarget $target
        Assert-Equal "Unsafe" $state.Status
        Assert-Throws { Set-TweakJunction -LinkPath $link -ExpectedTarget $target } "real directory"
        Assert-True (Test-Path -LiteralPath $link -PathType Container)
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "rejects non-junction reparse points as unsafe tweak paths" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $link = Join-Path $root "live/com.kpk.unity-asset-links"
        $symbolicTarget = Join-Path $root "symbolic-target"
        $expectedTarget = Join-Path $root "source/codex-tweak"
        New-Item -ItemType Directory -Path (Split-Path $link -Parent),
            $symbolicTarget, $expectedTarget -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $symbolicTarget "keep.txt"), "keep")
        [System.IO.File]::WriteAllText((Join-Path $expectedTarget "manifest.json"), '{}')
        New-Item -ItemType SymbolicLink -Path $link -Target $symbolicTarget | Out-Null

        $state = Get-TweakLinkState -LinkPath $link -ExpectedTarget $expectedTarget
        Assert-Equal "Unsafe" $state.Status
        Assert-Throws { Set-TweakJunction -LinkPath $link -ExpectedTarget $expectedTarget } "unsupported reparse point"
        Assert-Throws { Remove-TweakLink -LinkPath $link } "unsupported reparse point"
        Assert-Equal "SymbolicLink" (Get-Item -LiteralPath $link -Force).LinkType
        Assert-True (Test-Path -LiteralPath (Join-Path $symbolicTarget "keep.txt") -PathType Leaf)
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "corrects only a wrong junction target" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $link = Join-Path $root "live/com.kpk.unity-asset-links"
        $oldTarget = Join-Path $root "old/codex-tweak"
        $newTarget = Join-Path $root "new/codex-tweak"
        New-Item -ItemType Directory -Path (Split-Path $link -Parent), $oldTarget, $newTarget -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $newTarget "manifest.json"), '{}')
        New-Item -ItemType Junction -Path $link -Target $oldTarget | Out-Null
        Assert-Equal "WrongTarget" (Get-TweakLinkState $link $newTarget).Status
        Set-TweakJunction -LinkPath $link -ExpectedTarget $newTarget | Out-Null
        Assert-Equal "Current" (Get-TweakLinkState $link $newTarget).Status
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "recognizes and repairs a junction whose old target disappeared" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $link = Join-Path $root "live/com.kpk.unity-asset-links"
        $oldTarget = Join-Path $root "old/codex-tweak"
        $newTarget = Join-Path $root "new/codex-tweak"
        New-Item -ItemType Directory -Path (Split-Path $link -Parent), $oldTarget, $newTarget -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $newTarget "manifest.json"), '{}')
        New-Item -ItemType Junction -Path $link -Target $oldTarget | Out-Null
        Remove-Item -LiteralPath $oldTarget -Recurse -Force
        Assert-Equal "WrongTarget" (Get-TweakLinkState $link $newTarget).Status
        Set-TweakJunction -LinkPath $link -ExpectedTarget $newTarget | Out-Null
        Assert-Equal "Current" (Get-TweakLinkState $link $newTarget).Status
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "removes an exact tweak junction" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $target = Join-Path $root "target"
        $link = Join-Path $root "link"
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        New-Item -ItemType Junction -Path $link -Target $target | Out-Null
        Assert-True (Remove-TweakLink -LinkPath $link)
        Assert-True ($null -eq (Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue))
        Assert-True (Test-Path -LiteralPath $target -PathType Container)
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "refuses to remove an ordinary tweak directory" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Assert-Throws { Remove-TweakLink -LinkPath $root } "real directory"
        Assert-True (Test-Path -LiteralPath $root -PathType Container)
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Test-Case "removes a broken tweak junction without touching its old target" {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))
    try
    {
        $target = Join-Path $root "target"
        $link = Join-Path $root "link"
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        New-Item -ItemType Junction -Path $link -Target $target | Out-Null
        Remove-Item -LiteralPath $target -Recurse -Force
        Assert-True (Remove-TweakLink -LinkPath $link)
        Assert-True ($null -eq (Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue))
    }
    finally
    {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}

Complete-Tests
