<#
.SYNOPSIS
    List the post-quantum algorithms that Windows CNG (bcrypt.dll) offers on
    this machine.

.DESCRIPTION
    For the /pqc:migration audit (checklist item 52). CNG can have ML-KEM and
    ML-DSA even where SChannel doesn't use them for TLS; they are what .NET 10
    and P/Invoke code build on. ML-KEM is listed only under the key
    encapsulation operation class (0x80), which the common "all classes" mask
    0x7F leaves out, so this enumerates each class separately.

    Read-only: it only calls BCryptEnumAlgorithms.

    Exit codes: 0 at least one PQC algorithm found, 1 none found.

.PARAMETER All
    Also list the classical algorithms in each class.
#>
[CmdletBinding()]
param([switch]$All)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

if ([System.Environment]::OSVersion.Platform -ne 'Win32NT') {
    Write-Host 'CNG is Windows-only.'
    exit 1
}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class PqcCngEnum {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct BCRYPT_ALGORITHM_IDENTIFIER {
        public IntPtr pszName;
        public uint dwClass;
        public uint dwFlags;
    }

    [DllImport("bcrypt.dll")]
    private static extern int BCryptEnumAlgorithms(uint dwAlgOperations, out uint pAlgCount,
                                                   out IntPtr ppAlgList, uint dwFlags);

    [DllImport("bcrypt.dll")]
    private static extern void BCryptFreeBuffer(IntPtr pvBuffer);

    // Returns the algorithm names for one operation class, or throws with the NTSTATUS.
    public static string[] Names(uint operations) {
        uint count;
        IntPtr list;
        int status = BCryptEnumAlgorithms(operations, out count, out list, 0);
        if (status != 0) {
            throw new InvalidOperationException(String.Format("NTSTATUS 0x{0:X8}", status));
        }
        try {
            int size = Marshal.SizeOf(typeof(BCRYPT_ALGORITHM_IDENTIFIER));
            List<string> names = new List<string>();
            for (int i = 0; i < count; i++) {
                IntPtr item = new IntPtr(list.ToInt64() + (long)i * size);
                BCRYPT_ALGORITHM_IDENTIFIER id =
                    (BCRYPT_ALGORITHM_IDENTIFIER)Marshal.PtrToStructure(item, typeof(BCRYPT_ALGORITHM_IDENTIFIER));
                names.Add(Marshal.PtrToStringUni(id.pszName));
            }
            return names.ToArray();
        } finally {
            BCryptFreeBuffer(list);
        }
    }
}
'@

$classes = [ordered]@{
    'cipher (0x01)'                  = 0x01
    'hash (0x02)'                    = 0x02
    'asymmetric encryption (0x04)'   = 0x04
    'secret agreement (0x08)'        = 0x08
    'signature (0x10)'               = 0x10
    'RNG (0x20)'                     = 0x20
    'key derivation (0x40)'          = 0x40
    'key encapsulation (0x80)'       = 0x80
}
$pqc = '(?i)ML-?KEM|ML-?DSA|SLH-?DSA|Composite|LMS|XMSS|HSS|Kyber|Dilithium|SPHINCS|FN-?DSA|Falcon'

$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
# ProductName still says "Windows 10" on Windows 11; the build number tells them apart.
$product = if ([int]$cv.CurrentBuild -ge 22000) { $cv.ProductName -replace 'Windows 10', 'Windows 11' } else { $cv.ProductName }
Write-Host ("{0}, build {1}.{2}; PowerShell {3} {4}" -f $product, $cv.CurrentBuild, $cv.UBR,
            $PSVersionTable.PSEdition, $PSVersionTable.PSVersion)

$found = 0
foreach ($label in $classes.Keys) {
    try {
        $names = [PqcCngEnum]::Names([uint32]$classes[$label])
    } catch {
        Write-Host ("{0}: not enumerable ({1})" -f $label, $_.Exception.GetBaseException().Message)
        continue
    }
    $hits = @($names | Where-Object { $_ -match $pqc })
    $found += $hits.Count
    Write-Host ("{0}: {1} algorithm(s), PQC: {2}" -f $label, $names.Count,
                $(if ($hits.Count) { $hits -join ', ' } else { 'none' }))
    if ($All -and $names.Count) { Write-Host ('    ' + (($names | Sort-Object) -join ', ')) }
}

if ($found) {
    Write-Host 'RESULT: CNG offers post-quantum algorithms (usable from .NET 10 or P/Invoke; SChannel TLS is separate, see schannel-probe.ps1).'
    exit 0
}
Write-Host 'RESULT: no post-quantum algorithms in CNG on this machine.'
exit 1
