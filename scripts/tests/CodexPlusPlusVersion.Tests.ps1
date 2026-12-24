$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "TestHarness.ps1")
$scriptsRoot = Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $scriptsRoot "release/CodexPlusPlusRelease.psm1") -Force

function Resolve-TestCodexPlusPlusRelease
{
    param([hashtable] $Release, [string] $Commit)

    & (Get-Module CodexPlusPlusRelease) {
        param($Release, $Commit)

        function Invoke-RestMethod
        {
            param([string] $Uri)
            $repositoryUri = "https://api.github.com/repos/kpkhxlgy0/codex-plusplus"
            switch ($Uri)
            {
                "$repositoryUri/releases/latest" {
                    if ($null -eq $Release) { throw "Simulated GitHub request failure." }
                    return [pscustomobject] $Release
                }
                "$repositoryUri/commits/$($Release.tag_name)" { return [pscustomobject] @{ sha = $Commit } }
                default { throw "Unexpected release lookup request: $Uri" }
            }
        }

        Get-CodexPlusPlusLatestRelease
    } $Release $Commit
}

Test-Case "resolves the current stable release tag and its full commit each time" {
    $commit = "0123456789abcdef0123456789abcdef01234567"
    foreach ($version in @("2.7.3", "2.8.0"))
    {
        $release = Resolve-TestCodexPlusPlusRelease -Release @{
            tag_name = "v$version"
            draft = $false
            prerelease = $false
        } -Commit $commit
        Assert-True ($release.Version -is [version])
        Assert-Equal ([version] $version) $release.Version
        Assert-Equal $commit $release.Commit
    }
}

Test-Case "rejects draft, prerelease, and malformed stable release metadata" {
    foreach ($release in @(
            @{ tag_name = "v2.7.3"; draft = $true; prerelease = $false },
            @{ tag_name = "v2.7.3"; draft = $false; prerelease = $true },
            @{ tag_name = "v2.7.3-beta"; draft = $false; prerelease = $false }))
    {
        Assert-Throws {
            Resolve-TestCodexPlusPlusRelease -Release $release -Commit "0123456789abcdef0123456789abcdef01234567"
        } "Could not resolve the latest stable Codex\+\+ release"
    }
}

Test-Case "rejects a short commit SHA and a failed GitHub request" {
    $release = @{ tag_name = "v2.7.3"; draft = $false; prerelease = $false }
    Assert-Throws {
        Resolve-TestCodexPlusPlusRelease -Release $release -Commit "0123456"
    } "Expected a full GitHub commit SHA"
    Assert-Throws {
        Resolve-TestCodexPlusPlusRelease -Release $null -Commit ""
    } "Simulated GitHub request failure"
}

Complete-Tests
