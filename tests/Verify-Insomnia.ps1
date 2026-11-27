# Verify-Insomnia.ps1 - read-only check of a running Insomnia. No arguments.
# Run on: the machine running Insomnia | PowerShell | current user (elevated shell adds the powercfg section)
& {
    $ErrorActionPreference = 'Stop'
    $toolName = 'Verify-Insomnia'
    $SB = New-Object System.Text.StringBuilder
    $start = Get-Date
    $dataDir = Join-Path $env:APPDATA 'Insomnia'
    $null = $SB.AppendLine("=== $toolName ===")
    $null = $SB.AppendLine("START: $($start.ToString('yyyy-MM-dd HH:mm:ss'))")
    $null = $SB.AppendLine("HOST:  $env:COMPUTERNAME")
    $null = $SB.AppendLine("USER:  $env:USERDOMAIN\$env:USERNAME")
    $null = $SB.AppendLine('')

    try {
        # 1. Process
        $null = $SB.AppendLine('--- 1. Insomnia process ---')
        try {
            $procs = @(Get-Process -Name Insomnia -ErrorAction SilentlyContinue)
            if ($procs.Count -eq 0) { $null = $SB.AppendLine('NOT RUNNING') }
            else { foreach ($p in $procs) { $null = $SB.AppendLine("RUNNING  PID=$($p.Id)  Started=$($p.StartTime.ToString('yyyy-MM-dd HH:mm:ss'))  Path=$($p.Path)") } }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')

        # 2. powercfg /requests
        $null = $SB.AppendLine('--- 2. powercfg /requests ---')
        try {
            $id = [Security.Principal.WindowsIdentity]::GetCurrent()
            $isAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            if (-not $isAdmin) {
                $null = $SB.AppendLine('needs elevated shell')
            } else {
                $out = (& powercfg /requests) -join "`r`n"
                $null = $SB.AppendLine($out)
                foreach ($cat in 'DISPLAY', 'SYSTEM') {
                    $m = [regex]::Match($out, "(?ms)^$cat`:\s*\r?\n(.*?)(?=^\w+:\s*\r?$|\z)")
                    $hit = $m.Success -and ($m.Groups[1].Value -match 'Insomnia\.exe')
                    $null = $SB.AppendLine("Insomnia.exe under ${cat}: $(if ($hit) { 'YES' } else { 'NO' })")
                }
            }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')

        # 3. Idle seconds
        $null = $SB.AppendLine('--- 3. Current idle seconds (GetLastInputInfo) ---')
        try {
            if (-not ('InsomniaVerify.Idle' -as [type])) {
                Add-Type -Namespace InsomniaVerify -Name Idle -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
[DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
public static double Seconds() {
    LASTINPUTINFO l = new LASTINPUTINFO();
    l.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
    if (!GetLastInputInfo(ref l)) return -1;
    return unchecked((uint)Environment.TickCount - l.dwTime) / 1000.0;
}
'@
            }
            $idle = [InsomniaVerify.Idle]::Seconds()
            if ($idle -lt 0) { $null = $SB.AppendLine('GetLastInputInfo failed') }
            else { $null = $SB.AppendLine(("Idle: {0:N1} s" -f $idle)) }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')

        # 4. Log tail
        $null = $SB.AppendLine('--- 4. insomnia.log (last 20 lines) ---')
        try {
            $log = Join-Path $dataDir 'insomnia.log'
            if (Test-Path $log) { $null = $SB.AppendLine(((Get-Content -Path $log -Tail 20) -join "`r`n")) }
            else { $null = $SB.AppendLine("Not found: $log") }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')

        # 5. settings.json
        $null = $SB.AppendLine('--- 5. settings.json ---')
        try {
            $set = Join-Path $dataDir 'settings.json'
            if (Test-Path $set) { $null = $SB.AppendLine((Get-Content -Path $set -Raw)) }
            else { $null = $SB.AppendLine("Not found: $set") }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')

        # 6. Run key
        $null = $SB.AppendLine('--- 6. HKCU Run value "Insomnia" ---')
        try {
            $v = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Insomnia' -ErrorAction SilentlyContinue).Insomnia
            if ($null -eq $v) { $null = $SB.AppendLine('(not set)') } else { $null = $SB.AppendLine($v) }
        } catch { $null = $SB.AppendLine("ERROR: $($_.Exception.Message)") }
        $null = $SB.AppendLine('')
    }
    catch { $null = $SB.AppendLine("FATAL: $($_.Exception.Message)") }
    finally {
        $end = Get-Date
        $null = $SB.AppendLine("END: $($end.ToString('yyyy-MM-dd HH:mm:ss'))")
        $null = $SB.AppendLine("DURATION: $([math]::Round(($end - $start).TotalSeconds, 1)) s")
        try {
            if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir -Force | Out-Null }
            $file = Join-Path $dataDir ("verify-{0}.txt" -f $start.ToString('yyyyMMdd-HHmmss'))
            Set-Content -Path $file -Value $SB.ToString() -Encoding UTF8
            $null = $SB.AppendLine("Saved: $file")
        } catch { $null = $SB.AppendLine("Could not save output: $($_.Exception.Message)") }
        $SB.ToString()
    }
}
