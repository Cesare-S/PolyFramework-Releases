#requires -Version 5.1
& {
    $ErrorActionPreference = 'Stop'
    if ([Environment]::OSVersion.Platform -ne 'Win32NT') { throw 'Use install.sh on Unix systems.' }
    $machine = [Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITECTURE', 'Machine')
    if (!$machine) { $machine = $env:PROCESSOR_ARCHITEW6432 }
    if (!$machine) { $machine = $env:PROCESSOR_ARCHITECTURE }
    $arch = switch ($machine) {
        'AMD64' { 'amd64' }
        'ARM64' { 'arm64' }
        default { throw "Unsupported Windows architecture: $machine" }
    }
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        # .NET Framework needs the HTTP assembly loaded explicitly.
        $utility = [IO.Path]::Combine($PSHOME, 'Modules', 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Utility.psd1')
        Import-Module -Name $utility -Cmdlet Add-Type -Scope Local
        Microsoft.PowerShell.Utility\Add-Type -AssemblyName System.Net.Http
    }

    $dest = [IO.Path]::Combine($env:LOCALAPPDATA, 'PolyFramework\bin')
    $stage = [IO.Path]::Combine($dest, ('.poly-install-' + [guid]::NewGuid()))
    $null = [IO.Directory]::CreateDirectory($stage)
    $releases = 'https://github.com/Cesare-S/PolyFramework-Releases/releases'
    function Download($url, $path) {
        # Use a literal filesystem path, including on editions where -OutFile expands wildcards.
        $response = $client.GetAsync($url, [Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        try {
            $null = $response.EnsureSuccessStatusCode()
            $inputStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
            try {
                $outputStream = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
                try {
                    $inputStream.CopyTo($outputStream)
                } finally {
                    $outputStream.Dispose()
                }
            } finally {
                $inputStream.Dispose()
            }
        } finally {
            $response.Dispose()
        }
    }
    function Assert-Checksum($asset, $file) {
        $pattern = '^([0-9a-f]{64})  ' + [regex]::Escape($asset) + '$'
        $digest = $null
        foreach ($line in $checksums) {
            if ($line -cmatch $pattern) {
                if ($null -ne $digest) { throw "Duplicate checksum for $asset" }
                $digest = $Matches[1]
            }
        }
        if ($null -eq $digest) { throw "Missing checksum for $asset" }

        $sha256 = [Security.Cryptography.SHA256]::Create()
        try {
            $stream = [IO.File]::OpenRead($file)
            try {
                $hash = [BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '')
            } finally {
                $stream.Dispose()
            }
        } finally {
            $sha256.Dispose()
        }
        if ($hash -ne $digest) {
            throw "SHA-256 mismatch for $asset"
        }
    }
    function Fetch-Binary($asset) {
        $file = [IO.Path]::Combine($stage, $asset)
        Download "$base/$asset" $file
        Assert-Checksum $asset $file
    }
    function Activate-File($source, $name) {
        $target = [IO.Path]::Combine($dest, $name)
        try {
            if ([IO.File]::Exists($target)) {
                [IO.File]::Replace($source, $target, [IO.Path]::Combine($stage, "$name.old"))
            } else {
                [IO.File]::Move($source, $target)
            }
        } catch {
            throw "Unable to activate ${name}: $_"
        }
    }
    function Restore-File($name, $installed) {
        $target = [IO.Path]::Combine($dest, $name)
        $backup = [IO.Path]::Combine($stage, "$name.old")
        if ([IO.File]::Exists($backup)) {
            if ([IO.File]::Exists($target)) {
                # Windows PowerShell can marshal a null backup path as an empty string.
                [IO.File]::Replace($backup, $target, [IO.Path]::Combine($stage, "$name.failed"))
            } else {
                [IO.File]::Move($backup, $target)
            }
        } elseif ($installed) {
            [IO.File]::Delete($target)
        }
    }
    $cleanup = $true
    $client = $null
    try {
        $client = [Net.Http.HttpClient]::new()
        $version = $env:POLY_VERSION
        if (!$version) {
            $marker = [IO.Path]::Combine($stage, 'VERSION')
            Download "$releases/latest/download/VERSION" $marker
            $version = [IO.File]::ReadAllText($marker).Trim()
            if ($version.Contains('-')) { throw 'Latest release marker must identify a stable version' }
        }
        if ($version -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?\z') {
            throw 'Invalid release version'
        }
        $base = "$releases/download/v$version"
        $manifest = [IO.Path]::Combine($stage, 'SHA256SUMS')
        Download "$base/SHA256SUMS" $manifest
        $checksums = [IO.File]::ReadAllLines($manifest)
        if (!$env:POLY_VERSION) { Assert-Checksum 'VERSION' $marker }
        $native = "poly-windows-$arch.exe"
        $linux = "poly-linux-$arch"
        Fetch-Binary $native
        Fetch-Binary $linux
        $exe = [IO.Path]::Combine($stage, $native)
        $reported = & $exe --version
        if ($LASTEXITCODE -ne 0 -or $reported -cne "poly $version") { throw 'Unexpected executable version' }
        $companion = "$linux-$version"
        $activated = @()
        $activating = $companion
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        try {
            Activate-File ([IO.Path]::Combine($stage, $linux)) $companion
            $activated += $companion
            $activating = 'poly.exe'
            Activate-File $exe 'poly.exe'
            $activated += 'poly.exe'
            $activating = $null
            if (($userPath -split ';') -notcontains $dest) {
                [Environment]::SetEnvironmentVariable('Path', ("$dest;$userPath").TrimEnd(';'), 'User')
            }
        } catch {
            $originalError = $_
            try {
                # A failed Windows replacement can have already renamed the original.
                if ($activating) { Restore-File $activating $false }
                for ($i = $activated.Count - 1; $i -ge 0; $i--) {
                    Restore-File $activated[$i] $true
                }
            } catch {
                $cleanup = $false
                throw "Installation failed ($originalError). Rollback failed ($_). Backups are in $stage."
            }
            throw $originalError
        }
        if (($env:Path -split ';') -notcontains $dest) { $env:Path = "$dest;$env:Path" }
        [Console]::WriteLine("Installed poly $version in $dest. New terminals inherit the user PATH.")
    } finally {
        try {
            if ($client) { $client.Dispose() }
        } finally {
            if ($cleanup) { [IO.Directory]::Delete($stage, $true) }
        }
    }
}
