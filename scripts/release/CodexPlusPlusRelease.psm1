Set-StrictMode -Version Latest

$ErrorActionPreference = "Stop"

function Get-CodexPlusPlusLatestRelease
{
    [CmdletBinding()]
    param()

    $repositoryUri = "https://api.github.com/repos/kpkhxlgy0/codex-plusplus"
    $timeoutSeconds = 15
    $requestOptions = @{
        Headers = @{ Accept = "application/vnd.github+json" }
        TimeoutSec = $timeoutSeconds
        ErrorAction = "Stop"
    }
    if ($PSVersionTable.PSVersion -ge [version] "7.4")
    {
        $requestOptions.OperationTimeoutSeconds = $timeoutSeconds
    }

    try
    {
        $release = Invoke-RestMethod -Uri "$repositoryUri/releases/latest" @requestOptions
        if ($release -is [array] -or $release.draft -isnot [bool] -or $release.draft -or
            $release.prerelease -isnot [bool] -or $release.prerelease)
        {
            throw "Expected a published stable GitHub release."
        }

        $tag = $release.tag_name
        $version = $null
        if ($tag -isnot [string] -or $tag -cnotmatch '\Av(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z' -or
            ![version]::TryParse($tag.Substring(1), [ref] $version))
        {
            throw "Expected a stable Codex++ release tag in vX.Y.Z format, found '$tag'."
        }

        $tagCommit = Invoke-RestMethod -Uri "$repositoryUri/commits/$tag" @requestOptions
        if ($tagCommit -is [array] -or $tagCommit.sha -isnot [string] -or
            $tagCommit.sha -cnotmatch '\A[0-9a-fA-F]{40}\z')
        {
            throw "Expected a full GitHub commit SHA for Codex++ release tag $tag."
        }

        return [pscustomobject] @{
            Version = $version
            Commit = $tagCommit.sha
        }
    }
    catch
    {
        throw "Could not resolve the latest stable Codex++ release from GitHub: $($_.Exception.Message)"
    }
}

Export-ModuleMember -Function Get-CodexPlusPlusLatestRelease
