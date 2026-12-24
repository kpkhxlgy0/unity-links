$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "TestHarness.ps1")

Test-Case "focused maintenance modules import independently and isolate domain APIs" {
    $scriptsRoot = Split-Path $PSScriptRoot -Parent
    $modulePaths = [ordered] @{
        UnityLinkCommon = Join-Path $scriptsRoot "UnityLinkCommon.psm1"
        UnityPackageMaintenance = Join-Path $scriptsRoot "UnityPackageMaintenance.psm1"
        CodexTweakLink = Join-Path $scriptsRoot "CodexTweakLink.psm1"
    }

    foreach ($modulePath in $modulePaths.Values)
    {
        Assert-True (Test-Path -LiteralPath $modulePath -PathType Leaf) "Focused module is missing: $modulePath"
    }

    $modules = @{}
    foreach ($entry in $modulePaths.GetEnumerator())
    {
        $modules[$entry.Key] = Import-Module $entry.Value -Force -PassThru
    }

    Assert-True $modules.UnityLinkCommon.ExportedFunctions.ContainsKey("Get-UnityLinkRepositoryLayout")
    Assert-True (!$modules.UnityLinkCommon.ExportedFunctions.ContainsKey("Update-UnityManifestText"))
    Assert-True (!$modules.UnityLinkCommon.ExportedFunctions.ContainsKey("Get-TweakLinkState"))

    Assert-True $modules.UnityPackageMaintenance.ExportedFunctions.ContainsKey("Update-UnityManifestText")
    Assert-True (!$modules.UnityPackageMaintenance.ExportedFunctions.ContainsKey("Get-TweakLinkState"))

    Assert-True $modules.CodexTweakLink.ExportedFunctions.ContainsKey("Get-TweakLinkState")
    Assert-True (!$modules.CodexTweakLink.ExportedFunctions.ContainsKey("Update-UnityManifestText"))

    $layout = UnityLinkCommon\Get-UnityLinkRepositoryLayout -RepositoryRoot "D:\Tools\unity-links"
    Assert-Equal "D:\Tools\unity-links\claude-tweak" $layout.ClaudeTweakRoot
    Assert-Equal "D:\Tools\unity-links\claude-tweak\manifest.json" $layout.ClaudeTweakManifest
    Assert-Equal "D:\Tools\unity-links\unity-package" $layout.PackageRoot

    $dependency = UnityPackageMaintenance\Get-UnityPackageManifestValue `
        -UnityProjectRoot "D:\Projects\Example" `
        -PackageRoot "D:\Projects\Example\Tools\unity-links\unity-package"
    Assert-Equal "file:../Tools/unity-links/unity-package" $dependency

    $missingLink = CodexTweakLink\Get-TweakLinkState `
        -LinkPath (Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString("N"))) `
        -ExpectedTarget "D:\Tools\unity-links\codex-tweak"
    Assert-Equal "Missing" $missingLink.Status
}

Test-Case "public entry points reject Windows PowerShell below version 7 before execution" {
    $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    $windowsPowerShell = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"
    Assert-True (Test-Path -LiteralPath $windowsPowerShell -PathType Leaf) `
        "Windows PowerShell 5.1 is required for the compatibility guard test."

    $entryPoints = @(
        "Install-UnityPackage.ps1",
        "Inject-CodexPlusPlus.ps1",
        "Uninject-CodexPlusPlus.ps1",
        "Inject-ClaudePlusPlus.ps1",
        "Uninject-ClaudePlusPlus.ps1")

    foreach ($entryPointName in $entryPoints)
    {
        $entryPoint = Join-Path $repositoryRoot $entryPointName
        $output = & $windowsPowerShell -NoLogo -NoProfile -File $entryPoint -CheckOnly 2>&1 | Out-String
        $exitCode = $LASTEXITCODE

        Assert-True ($exitCode -ne 0) "$entryPointName unexpectedly ran under Windows PowerShell 5.1."
        Assert-True ($output -match "#requires") `
            "$entryPointName did not fail through its PowerShell version requirement.`n$output"
    }
}

foreach ($provider in @("Codex", "Claude"))
{
    Test-Case "$provider++ entry points only manage their Tweak junction" {
        $repositoryRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        $tweakPath = $provider.ToLowerInvariant() + "-plusplus/tweaks/com.kpk.unity-asset-links"
        Assert-True (!(Test-Path -LiteralPath (Join-Path $repositoryRoot "Install-${provider}PlusPlus.ps1")))
        foreach ($operation in @("Inject", "Uninject"))
        {
            $entryPoint = Join-Path $repositoryRoot "$operation-${provider}PlusPlus.ps1"
            $text = Get-Content -LiteralPath $entryPoint -Raw

            Assert-True ($text.Contains($tweakPath))
            Assert-True ($text.Contains('CodexTweakLink.psm1'))
            Assert-True (!$text.Contains('Start-Process'))
            Assert-True (!$text.Contains('Stop-Process'))
            Assert-True (!$text.Contains('Get-AppxPackage'))
            Assert-True (!$text.Contains('Registry'))
        }
    }
}

Complete-Tests
