<#
.SYNOPSIS
    Does this Windows machine's TLS client (SChannel) offer the hybrid
    post-quantum group X25519MLKEM768?

.DESCRIPTION
    For the /pqc:migration audit (checklist item 51). On Windows, .NET
    Framework and modern .NET both use SChannel, whose hybrid groups ship
    off by default, so a server that negotiates ML-KEM says nothing about
    what our own clients get.

    Method: start a throwaway `openssl s_server` (OpenSSL 3.5 or later) on
    localhost, connect to it from the PowerShell running this script, and
    read back the groups the client offered. Then repeat against a server
    that accepts ONLY X25519MLKEM768: the handshake succeeds only if the
    client really offers it. Run it under both Windows PowerShell 5.1
    (.NET Framework) and pwsh 7 (.NET); they can differ.

    Only key exchange is probed. The test certificate is a one-day ECDSA
    P-256 fixture on purpose: SChannel can't validate an ML-DSA certificate,
    and the certificate doesn't affect which key-exchange group is chosen.

    Read-only: changes no registry, policy or certificate store. The
    temporary key and certificate live in a temp directory that is deleted
    afterwards. Certificate validation is skipped only for the localhost
    connection this script makes, inside this process.

    Exit codes: 0 offers the hybrid, 1 classical only, 2 could not test.

.PARAMETER OpenSsl
    Path to openssl.exe 3.5+. By default, searched on PATH and in common
    MSYS2 and Git for Windows locations. Git for Windows' own OpenSSL is
    too old.
#>
[CmdletBinding()]
param([string]$OpenSsl)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

# Any unexpected error means "could not test" (2), never "classical only" (1).
trap { Write-Host "  ERROR: $($_.Exception.Message)"; Write-Host '  RESULT: INCONCLUSIVE (script error).'; exit 2 }

function Get-OpenSslVersion([string]$exe) {
    try {
        $v = & $exe version 2>$null
        if ($v -match 'OpenSSL (\d+)\.(\d+)\.(\d+)') {
            return [version]("{0}.{1}.{2}" -f $Matches[1], $Matches[2], $Matches[3])
        }
    } catch { }
    return $null
}

function Find-OpenSsl {
    $candidates = @()
    $onPath = Get-Command openssl.exe -All -ErrorAction SilentlyContinue
    if ($onPath) { $candidates += $onPath | ForEach-Object { $_.Source } }
    $candidates += 'C:\msys64\ucrt64\bin\openssl.exe', 'C:\msys64\mingw64\bin\openssl.exe',
                   'C:\msys64\clang64\bin\openssl.exe', 'C:\msys64\usr\bin\openssl.exe',
                   "$env:ProgramFiles\OpenSSL-Win64\bin\openssl.exe",
                   "$env:ProgramFiles\Git\mingw64\bin\openssl.exe",
                   "$env:ProgramFiles\Git\usr\bin\openssl.exe"
    $best = $null; $bestVer = $null
    foreach ($c in ($candidates | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $c)) { continue }
        $ver = Get-OpenSslVersion $c
        Write-Host ("  found {0}  {1}" -f $c, $(if ($ver) { $ver } else { '(no version)' }))
        if ($ver -and ($null -eq $bestVer -or $ver -gt $bestVer)) { $best = $c; $bestVer = $ver }
    }
    return $best
}

function Get-FreePort {
    $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    return $port
}

function Wait-Port([int]$port, [int]$timeoutMs = 10000) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
        $c = New-Object System.Net.Sockets.TcpClient
        try { $c.Connect('127.0.0.1', $port); return $true }
        catch { Start-Sleep -Milliseconds 200 }
        finally { $c.Close() }
    }
    return $false
}

# Fetch https://localhost:$port/ with THIS PowerShell's .NET stack, skipping
# certificate validation for this request only. Returns the page or throws.
function Invoke-LocalTls([int]$port) {
    $url = "https://localhost:$port/"
    if ($PSVersionTable.PSEdition -eq 'Core') {
        return (Invoke-WebRequest -Uri $url -SkipCertificateCheck -UseBasicParsing -TimeoutSec 15).Content
    }
    # Windows PowerShell 5.1 / .NET Framework 4.5+: HttpWebRequest has a
    # per-request validation callback, so no global callback is installed.
    $tls13 = [System.Net.SecurityProtocolType]12288   # Tls13; not named in older enums
    $saved = [System.Net.ServicePointManager]::SecurityProtocol
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = $saved -bor $tls13
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Timeout = 15000
        $req.ServerCertificateValidationCallback = { param($s, $c, $ch, $e) $true }
        $resp = $req.GetResponse()
        try { return (New-Object System.IO.StreamReader($resp.GetResponseStream())).ReadToEnd() }
        finally { $resp.Close() }
    } finally {
        [System.Net.ServicePointManager]::SecurityProtocol = $saved
    }
}

function Test-Server([string]$exe, [string]$dir, [string]$groups) {
    $port = Get-FreePort
    $log = Join-Path $dir "s_server-$port.log"
    $serverArgs = @('s_server', '-accept', "127.0.0.1:$port",
                    '-cert', ('"{0}"' -f (Join-Path $dir 'cert.pem')),
                    '-key', ('"{0}"' -f (Join-Path $dir 'key.pem')),
                    '-tls1_3', '-groups', $groups, '-www', '-quiet')
    $p = Start-Process -FilePath $exe -ArgumentList $serverArgs -PassThru -NoNewWindow `
                       -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    try {
        if (-not (Wait-Port $port)) {
            $err = if (Test-Path "$log.err") { (Get-Content "$log.err" -Raw) } else { '' }
            return [pscustomobject]@{ Ok = $false; Detail = "s_server did not start. $err"; Page = '' }
        }
        try {
            $page = Invoke-LocalTls $port
            return [pscustomobject]@{ Ok = $true; Detail = 'handshake succeeded'; Page = [string]$page }
        } catch {
            return [pscustomobject]@{ Ok = $false; Detail = 'handshake failed: ' + $_.Exception.GetBaseException().Message; Page = '' }
        }
    } finally {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        $p.WaitForExit(5000) | Out-Null
    }
}

# ---- machine facts
Write-Host '== Machine'
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
# ProductName still says "Windows 10" on Windows 11; the build number tells them apart.
$product = if ([int]$cv.CurrentBuild -ge 22000) { $cv.ProductName -replace 'Windows 10', 'Windows 11' } else { $cv.ProductName }
$display = if ($cv.PSObject.Properties['DisplayVersion']) { $cv.DisplayVersion } else { '' }
Write-Host ("  {0} {1}, build {2}.{3}" -f $product, $display, $cv.CurrentBuild, $cv.UBR)
Write-Host ("  PowerShell {0} {1}, CLR {2}" -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion, [System.Environment]::Version)
foreach ($kb in 'KB5089573', 'KB5095091') {
    $hf = Get-HotFix -Id $kb -ErrorAction SilentlyContinue
    Write-Host ("  {0}: {1}" -f $kb, $(if ($hf) { "installed $($hf.InstalledOn)" } else { 'not listed by Get-HotFix (a cumulative update may still include it)' }))
}
if (Get-Command Get-TlsEccCurve -ErrorAction SilentlyContinue) {
    Write-Host ('  Get-TlsEccCurve: ' + ((Get-TlsEccCurve) -join ', '))
} else {
    Write-Host '  Get-TlsEccCurve: not available in this PowerShell (try Windows PowerShell 5.1)'
}

# ---- OpenSSL
Write-Host '== OpenSSL'
if (-not $OpenSsl) { $OpenSsl = Find-OpenSsl }
$ver = if ($OpenSsl) { Get-OpenSslVersion $OpenSsl } else { $null }
if (-not $ver -or $ver -lt [version]'3.5.0') {
    Write-Host '  RESULT: cannot test. Need OpenSSL 3.5 or later (for example MSYS2 ucrt64: pacman -S mingw-w64-ucrt-x86_64-openssl), then pass -OpenSsl <path>.'
    exit 2
}
Write-Host "  using $OpenSsl ($ver)"

$dir = Join-Path ([System.IO.Path]::GetTempPath()) ("pqc-schannel-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    $env:MSYS_NO_PATHCONV = '1'   # stop MSYS from rewriting /CN=localhost into a path
    # openssl req writes progress to stderr. Under 'Stop', Windows PowerShell
    # 5.1 turns any native stderr into a terminating error, even with 2>$null.
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & $OpenSsl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 `
        -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost' `
        -keyout (Join-Path $dir 'key.pem') -out (Join-Path $dir 'cert.pem') 2>&1 | Out-Null
    $ErrorActionPreference = $eap
    if (-not (Test-Path (Join-Path $dir 'cert.pem'))) { throw 'openssl req failed to create the test certificate' }

    Write-Host '== Probe 1: server accepts X25519MLKEM768 or X25519; what does the client offer?'
    $r1 = Test-Server $OpenSsl $dir 'X25519MLKEM768:X25519'
    Write-Host "  $($r1.Detail)"
    # Only the client's groups: the -www page also echoes s_server's own
    # command line, which names the server's groups (and the temp path).
    $groupLines = @($r1.Page -split "`r?`n" | Where-Object { $_ -match '^(Supported|Shared) (groups|curves|elliptic curves):' })
    $groupLines | ForEach-Object { Write-Host "  server saw: $_" }

    Write-Host '== Probe 2: server accepts ONLY X25519MLKEM768'
    $r2 = Test-Server $OpenSsl $dir 'X25519MLKEM768'
    Write-Host "  $($r2.Detail)"

    Write-Host '== Result'
    $offered = @($groupLines | Where-Object { $_ -match '^Supported' -and $_ -match '(?i)X25519MLKEM768' }).Count -gt 0
    if ($r2.Ok) {
        Write-Host '  OFFERS X25519MLKEM768: this client stack negotiates hybrid post-quantum key exchange.'
        $code = 0
    } elseif ($r1.Ok) {
        Write-Host ('  CLASSICAL ONLY: TLS 1.3 works, but the client does not offer X25519MLKEM768' +
                    $(if ($offered) { ' (the server page lists it, yet the hybrid-only handshake failed: see above).' } else { '.' }))
        $code = 1
    } else {
        Write-Host '  INCONCLUSIVE: even the classical probe failed (TLS 1.3 disabled, or a local problem). See the details above.'
        $code = 2
    }
} finally {
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}
exit $code
