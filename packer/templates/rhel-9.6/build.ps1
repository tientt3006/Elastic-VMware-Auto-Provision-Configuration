<#
.SYNOPSIS
    Offline RHEL 9.6 Golden Template Packer Build Wrapper (Windows PowerShell)
.DESCRIPTION
    Builds a generalized RHEL 9.6 VMware vSphere Template using 12 GB rhel-9.6-x86_64-dvd.iso
    with zero network/DHCP/HTTP/SSH dependency between the workstation and the VM:
      - Kickstart (ks.cfg) is delivered via virtual CD-ROM labeled OEMDRV
      - communicator = "none" (no DHCP, no SSH port 22 reachability required)
      - All packages come offline from the 12 GB DVD (BaseOS + AppStream)
      - SHA-512 crypt password hash is generated in-memory and cleared on exit
#>
[CmdletBinding()]
param(
    [string]$VarFile = "packer.pkrvars.hcl",
    [string]$VCenterPassword = $env:PKR_VAR_vcenter_password,
    [string]$GuestPassword = $env:PKR_VAR_ssh_password,
    [switch]$ValidateOnly,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Push-Location $ScriptDir

function New-Sha512CryptHash {
    param([string]$PlainPassword)

    # Prefer OpenSSL if available on PATH
    $opensslCmd = Get-Command openssl -ErrorAction SilentlyContinue
    if ($opensslCmd) {
        $hash = & openssl passwd -6 -- $PlainPassword 2>$null
        if ($LASTEXITCODE -eq 0 -and $hash -match '^\$6\$') {
            return $hash.Trim()
        }
    }

    # Pure Python 3 standard-library SHA-512 crypt ($6$) generator (Windows Python 3.12+ compatible)
    $pyCode = @'
import hashlib, secrets, sys

B64 = "./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

def b64_from_24bit(b2, b1, b0, n):
    w = (b2 << 16) | (b1 << 8) | b0
    out = []
    for _ in range(n):
        out.append(B64[w & 0x3f])
        w >>= 6
    return "".join(out)

def sha512_crypt(password: str, rounds: int = 5000) -> str:
    salt = "".join(secrets.choice(B64) for _ in range(16))
    p = password.encode("utf-8")
    s = salt.encode("ascii")
    plen, slen = len(p), len(s)

    alt = hashlib.sha512(p + s + p).digest()
    ctx = hashlib.sha512(p + s)
    n = plen
    while n > 64:
        ctx.update(alt)
        n -= 64
    ctx.update(alt[:n])
    n = plen
    while n > 0:
        ctx.update(alt if (n & 1) else p)
        n >>= 1
    digest = ctx.digest()

    dp_ctx = hashlib.sha512()
    for _ in range(plen):
        dp_ctx.update(p)
    dp = dp_ctx.digest()
    p_seq = (dp * (plen // 64)) + dp[:plen % 64]

    ds_ctx = hashlib.sha512()
    for _ in range(16 + digest[0]):
        ds_ctx.update(s)
    ds = ds_ctx.digest()
    s_seq = (ds * (slen // 64)) + ds[:slen % 64]

    c = digest
    for i in range(rounds):
        r = hashlib.sha512()
        r.update(p_seq if (i & 1) else c)
        if i % 3:
            r.update(s_seq)
        if i % 7:
            r.update(p_seq)
        r.update(c if (i & 1) else p_seq)
        c = r.digest()

    order = [
        (0, 21, 42, 4), (22, 43, 1, 4), (44, 2, 23, 4), (3, 24, 45, 4),
        (25, 46, 4, 4), (47, 5, 26, 4), (6, 27, 48, 4), (28, 49, 7, 4),
        (50, 8, 29, 4), (9, 30, 51, 4), (31, 52, 10, 4), (53, 11, 32, 4),
        (12, 33, 54, 4), (34, 55, 13, 4), (56, 14, 35, 4), (15, 36, 57, 4),
        (37, 58, 16, 4), (59, 17, 38, 4), (18, 39, 60, 4), (40, 61, 19, 4),
        (62, 20, 41, 4)
    ]
    encoded = "".join(b64_from_24bit(c[a], c[b], c[d], n) for a, b, d, n in order) + b64_from_24bit(0, 0, c[63], 2)
    return f"$6${salt}${encoded}"

print(sha512_crypt(sys.argv[1]))
'@
    $pyHash = & python -c $pyCode $PlainPassword
    if ($LASTEXITCODE -ne 0 -or -not ($pyHash -match '^\$6\$')) {
        throw "Failed to generate SHA-512 crypt hash for Kickstart password."
    }
    return $pyHash.Trim()
}

try {
    if (-not (Test-Path $VarFile)) {
        if (Test-Path "$VarFile.example") {
            Copy-Item "$VarFile.example" $VarFile
            Write-Host "[INFO] Created $VarFile from $VarFile.example. Update target vCenter and ISO path before building." -ForegroundColor Yellow
            if (-not $ValidateOnly) {
                exit 1
            }
        } else {
            throw "Variable file '$VarFile' not found."
        }
    }

    if (-not $ValidateOnly) {
        if ([string]::IsNullOrEmpty($VCenterPassword)) {
            $secVc = Read-Host "Enter vCenter password" -AsSecureString
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secVc)
            $VCenterPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
        if ([string]::IsNullOrEmpty($GuestPassword)) {
            $secOs = Read-Host "Enter template OS user password (for Kickstart SHA-512 hash)" -AsSecureString
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secOs)
            $GuestPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    } else {
        if ([string]::IsNullOrEmpty($VCenterPassword)) { $VCenterPassword = "validate-dummy-vcenter" }
        if ([string]::IsNullOrEmpty($GuestPassword)) { $GuestPassword = "validate-dummy-guest" }
    }

    $passwordHash = New-Sha512CryptHash -PlainPassword $GuestPassword

    $env:PKR_VAR_vcenter_password  = $VCenterPassword
    $env:PKR_VAR_ssh_password      = $GuestPassword
    $env:PKR_VAR_ssh_password_hash = $passwordHash

    # Optional SSH public key auto-discovery
    $pubKeyPath = @(
        (Join-Path $env:USERPROFILE ".ssh\id_ed25519.pub"),
        (Join-Path $env:USERPROFILE ".ssh\id_rsa.pub")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($pubKeyPath) {
        $env:PKR_VAR_ssh_public_key = (Get-Content -Raw $pubKeyPath).Trim()
    }

    if (-not (Test-Path "manifests")) {
        New-Item -ItemType Directory -Path "manifests" | Out-Null
    }

    Write-Host "==> [1/3] Initializing Packer plugins..." -ForegroundColor Cyan
    packer init .
    if ($LASTEXITCODE -ne 0) { throw "packer init failed." }

    Write-Host "==> [2/3] Validating RHEL 9.6 offline template configuration..." -ForegroundColor Cyan
    packer validate "-var-file=$VarFile" .
    if ($LASTEXITCODE -ne 0) { throw "packer validate failed." }

    if ($ValidateOnly) {
        Write-Host "==> Validation passed cleanly." -ForegroundColor Green
        exit 0
    }

    Write-Host "==> [3/3] Starting offline RHEL 9.6 template build (zero-network CD-ROM mode)..." -ForegroundColor Cyan
    $buildArgs = @("build", "-var-file=$VarFile")
    if ($Force) { $buildArgs += "-force" }
    $buildArgs += "."

    & packer @buildArgs
    exit $LASTEXITCODE
}
finally {
    $env:PKR_VAR_vcenter_password  = $null
    $env:PKR_VAR_ssh_password      = $null
    $env:PKR_VAR_ssh_password_hash = $null
    $env:PKR_VAR_ssh_public_key    = $null
    Pop-Location
}
