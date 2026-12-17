# LsaFix.ps1 - checks and fixes the LSA Policy DACL size before a Windows 7 -> 8 upgrade.
# Runs as SYSTEM (started by LsaFix.cmd). Works with the PowerShell 2.0 built into Windows 7.
#   -Mode Check : report only, change nothing
#   -Mode Apply : back up the key, set the DACL's declared size to the size its entries use, verify
param([string]$Mode = "Check")

$ErrorActionPreference = "Stop"
$dir  = "C:\LsaFix"
$log  = Join-Path $dir "log.txt"
$done = Join-Path $dir "done.txt"
$key  = "HKLM\SECURITY\Policy\SecDesc"

function Log([string]$m) { Add-Content -Path $log -Value $m }

function Export-Key([string]$path) {
    & reg.exe export $key $path /y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "reg export failed (exit code $LASTEXITCODE)." }
}

function Read-SecDesc([string]$path) {
    $lines = @(Get-Content -Path $path)
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -like '@=hex(0):*') { $start = $i; break }
    }
    if ($start -lt 0) { throw "No @=hex(0): value found in the export." }

    $hex  = ""
    $i    = $start
    $text = $lines[$i].Substring(9)
    while ($true) {
        $t = $text.Trim()
        $more = $t.EndsWith("\")
        if ($more) { $t = $t.Substring(0, $t.Length - 1) }
        $hex += $t
        if (-not $more) { break }
        $i++
        $text = $lines[$i]
    }
    $end = $i

    $bytes = [byte[]]@($hex.Split(",") | Where-Object { $_.Trim() -ne "" } | ForEach-Object { [Convert]::ToByte($_.Trim(), 16) })

    if ($bytes.Length -lt 20 -or $bytes[0] -ne 1) { throw "The value is not a security descriptor." }
    $control = [BitConverter]::ToUInt16($bytes, 2)
    if (($control -band 0x8000) -eq 0) { throw "The security descriptor is not self-relative." }
    if (($control -band 0x0004) -eq 0) { throw "The security descriptor has no DACL." }

    $daclOff = [int][BitConverter]::ToUInt32($bytes, 16)
    if ($daclOff -lt 20 -or ($daclOff + 8) -gt $bytes.Length) { throw "DACL offset $daclOff is outside the data." }

    $aclRev   = $bytes[$daclOff]
    $aclSize  = [int][BitConverter]::ToUInt16($bytes, $daclOff + 2)
    $aceCount = [int][BitConverter]::ToUInt16($bytes, $daclOff + 4)

    $pos  = $daclOff + 8
    $used = 8
    for ($n = 0; $n -lt $aceCount; $n++) {
        if (($pos + 4) -gt $bytes.Length) { throw "ACE $n runs past the end of the data." }
        $aceSize = [int][BitConverter]::ToUInt16($bytes, $pos + 2)
        if ($aceSize -lt 8 -or ($aceSize % 4) -ne 0) { throw "ACE $n has an invalid size ($aceSize)." }
        $pos  += $aceSize
        $used += $aceSize
    }

    return @{ Lines = $lines; Start = $start; End = $end; Bytes = $bytes;
              DaclOff = $daclOff; AclRev = $aclRev; AclSize = $aclSize; AceCount = $aceCount; Used = $used }
}

function Write-RegFile($sd, [string]$path) {
    $out = New-Object System.Collections.ArrayList
    for ($i = 0; $i -lt $sd.Start; $i++) { [void]$out.Add($sd.Lines[$i]) }

    $parts = @($sd.Bytes | ForEach-Object { $_.ToString("x2") })
    for ($p = 0; $p -lt $parts.Count; $p += 25) {
        $last  = [Math]::Min($p + 24, $parts.Count - 1)
        $chunk = ($parts[$p..$last]) -join ","
        if ($p -eq 0) { $line = "@=hex(0):" + $chunk } else { $line = "  " + $chunk }
        if ($last -lt ($parts.Count - 1)) { $line += ",\" }
        [void]$out.Add($line)
    }

    for ($i = $sd.End + 1; $i -lt $sd.Lines.Count; $i++) { [void]$out.Add($sd.Lines[$i]) }
    Set-Content -Path $path -Value $out -Encoding Unicode
}

try {
    Log "LsaFix, mode $Mode, $(Get-Date)"
    $current = Join-Path $dir "sd-current.reg"
    Export-Key $current
    $sd = Read-SecDesc $current

    Log "DACL at offset $($sd.DaclOff), revision $($sd.AclRev), $($sd.AceCount) entries."
    Log "Declared size: $($sd.AclSize) bytes. Entries use: $($sd.Used) bytes."

    if ($sd.Used -eq $sd.AclSize) {
        Log "RESULT: OK - the sizes match. No fix needed."
    }
    elseif ($sd.Used -gt $sd.AclSize) {
        throw "The entries are larger than the declared size. This is not the known problem; nothing was changed."
    }
    else {
        for ($k = $sd.DaclOff + $sd.Used; $k -lt ($sd.DaclOff + $sd.AclSize); $k++) {
            if ($k -ge $sd.Bytes.Length -or $sd.Bytes[$k] -ne 0) {
                throw "The extra bytes are not all zero. This is not the known problem; nothing was changed."
            }
        }
        $extra = $sd.AclSize - $sd.Used

        if ($Mode -ne "Apply") {
            Log "RESULT: NEEDS FIX - $extra extra zero bytes would make the Windows 8 upgrade hang."
        }
        else {
            $backup = Join-Path $dir ("sd-backup-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".reg")
            Copy-Item $current $backup
            Log "Backup saved to $backup"

            $new = [BitConverter]::GetBytes([UInt16]$sd.Used)
            $sd.Bytes[$sd.DaclOff + 2] = $new[0]
            $sd.Bytes[$sd.DaclOff + 3] = $new[1]

            $fixed = Join-Path $dir "sd-fixed.reg"
            Write-RegFile $sd $fixed
            & reg.exe import $fixed | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "reg import failed (exit code $LASTEXITCODE). The key was not changed." }

            $after = Join-Path $dir "sd-after.reg"
            Export-Key $after
            $check = Read-SecDesc $after
            Log "After the fix: declared size $($check.AclSize) bytes, entries use $($check.Used) bytes."
            if ($check.AclSize -eq $check.Used) {
                Log "RESULT: FIXED - the Windows 8 'keep everything' upgrade can go ahead."
            } else {
                throw "The sizes still don't match after the import. Restore with: reg import $backup (as SYSTEM)."
            }
        }
    }
}
catch {
    Log "ERROR: $_"
}
finally {
    Set-Content -Path $done -Value "done"
}
