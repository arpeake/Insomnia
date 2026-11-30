& {
    $ErrorActionPreference = 'Stop'
    $toolName = 'Draw-IconDrafts'
    $SB = [System.Text.StringBuilder]::new()
    $start = Get-Date
    [void]$SB.AppendLine("[$toolName] START $($start.ToString('s')) HOST $env:COMPUTERNAME USER $env:USERNAME")
    try {
        Add-Type -AssemblyName System.Drawing
        $root = Split-Path -Parent $PSScriptRoot
        $out = Join-Path $root 'assets\drafts'
        New-Item -ItemType Directory -Force $out | Out-Null

        function New-Color([string]$hex, [int]$a = 255) {
            $c = [System.Drawing.ColorTranslator]::FromHtml($hex)
            [System.Drawing.Color]::FromArgb($a, $c.R, $c.G, $c.B)
        }
        function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
            $p = [System.Drawing.Drawing2D.GraphicsPath]::new()
            $d = $r * 2
            $p.AddArc($x, $y, $d, $d, 180, 90)
            $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
            $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
            $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
            $p.CloseFigure()
            $p
        }
        function Add-Background($g, [int]$S) {
            $rect = [System.Drawing.RectangleF]::new(0, 0, $S, $S)
            $bg = New-RoundRect ($S * 0.03) ($S * 0.03) ($S * 0.94) ($S * 0.94) ($S * 0.2)
            $br = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, (New-Color '#24376B'), (New-Color '#0B1226'), 60)
            $g.FillPath($br, $bg)
            $br.Dispose(); $bg.Dispose()
        }
        function Add-Crescent($g, [float]$cx, [float]$cy, [float]$r, [float]$offX, [float]$offY, [float]$cutR, $brush) {
            $p1 = [System.Drawing.Drawing2D.GraphicsPath]::new(); $p1.AddEllipse($cx - $r, $cy - $r, 2 * $r, 2 * $r)
            $p2 = [System.Drawing.Drawing2D.GraphicsPath]::new(); $p2.AddEllipse($cx + $offX - $cutR, $cy + $offY - $cutR, 2 * $cutR, 2 * $cutR)
            $reg = [System.Drawing.Region]::new($p1); $reg.Exclude($p2)
            $g.FillRegion($brush, $reg)
            $reg.Dispose(); $p1.Dispose(); $p2.Dispose()
        }
        function Add-Star($g, [float]$cx, [float]$cy, [float]$r, $brush) {
            $pts = for ($i = 0; $i -lt 8; $i++) {
                $ang = [Math]::PI / 4 * $i - [Math]::PI / 2
                $rr = if ($i % 2 -eq 0) { $r } else { $r * 0.3 }
                [System.Drawing.PointF]::new($cx + $rr * [Math]::Cos($ang), $cy + $rr * [Math]::Sin($ang))
            }
            $g.FillPolygon($brush, [System.Drawing.PointF[]]$pts)
        }

        $gold = New-Color '#F7C948'
        $draw = @{
            # A: crescent moon and stars (matches the tray icon)
            'A-moon' = {
                param($g, $S)
                Add-Background $g $S
                $b = [System.Drawing.SolidBrush]::new($gold)
                Add-Crescent $g ($S * 0.46) ($S * 0.54) ($S * 0.30) ($S * 0.15) ($S * -0.10) ($S * 0.26) $b
                Add-Star $g ($S * 0.72) ($S * 0.27) ($S * 0.10) $b
                Add-Star $g ($S * 0.80) ($S * 0.52) ($S * 0.055) $b
                $b.Dispose()
            }
            # B: wide-open eye, gold iris
            'B-eye' = {
                param($g, $S)
                Add-Background $g $S
                $eye = [System.Drawing.Drawing2D.GraphicsPath]::new()
                $eye.AddBezier($S * 0.12, $S * 0.5, $S * 0.32, $S * 0.18, $S * 0.68, $S * 0.18, $S * 0.88, $S * 0.5)
                $eye.AddBezier($S * 0.88, $S * 0.5, $S * 0.68, $S * 0.82, $S * 0.32, $S * 0.82, $S * 0.12, $S * 0.5)
                $eye.CloseFigure()
                $w = [System.Drawing.SolidBrush]::new((New-Color '#F4F6FB'))
                $g.FillPath($w, $eye)
                $g.SetClip($eye)
                $b = [System.Drawing.SolidBrush]::new($gold)
                $g.FillEllipse($b, $S * 0.32, $S * 0.32, $S * 0.36, $S * 0.36)
                $n = [System.Drawing.SolidBrush]::new((New-Color '#0B1226'))
                $g.FillEllipse($n, $S * 0.42, $S * 0.42, $S * 0.16, $S * 0.16)
                $g.FillEllipse($w, $S * 0.52, $S * 0.40, $S * 0.06, $S * 0.06)
                $g.ResetClip()
                $w.Dispose(); $b.Dispose(); $n.Dispose(); $eye.Dispose()
            }
            # C: crescent moon with an open eye in its hollow
            'C-moon-eye' = {
                param($g, $S)
                Add-Background $g $S
                $b = [System.Drawing.SolidBrush]::new($gold)
                Add-Crescent $g ($S * 0.50) ($S * 0.50) ($S * 0.36) ($S * 0.17) ($S * 0.0) ($S * 0.30) $b
                $w = [System.Drawing.SolidBrush]::new((New-Color '#F4F6FB'))
                $g.FillEllipse($w, $S * 0.47, $S * 0.38, $S * 0.30, $S * 0.24)
                $n = [System.Drawing.SolidBrush]::new((New-Color '#0B1226'))
                $g.FillEllipse($n, $S * 0.555, $S * 0.43, $S * 0.13, $S * 0.14)
                $b.Dispose(); $w.Dispose(); $n.Dispose()
            }
        }

        function Render($block, [int]$size) {
            $S = 1024
            $big = [System.Drawing.Bitmap]::new($S, $S)
            $g = [System.Drawing.Graphics]::FromImage($big)
            $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
            & $block $g $S
            $g.Dispose()
            $small = [System.Drawing.Bitmap]::new($size, $size)
            $g2 = [System.Drawing.Graphics]::FromImage($small)
            $g2.InterpolationMode = 'HighQualityBicubic'; $g2.PixelOffsetMode = 'HighQuality'
            $g2.DrawImage($big, 0, 0, $size, $size)
            $g2.Dispose(); $big.Dispose()
            $small
        }

        # Preview sheet: each draft at 256, 48, 32, 16 on light and dark strips
        $sizes = 256, 48, 32, 16
        $names = $draw.Keys | Sort-Object
        $rowH = 300; $sheet = [System.Drawing.Bitmap]::new(760, $rowH * $names.Count)
        $gs = [System.Drawing.Graphics]::FromImage($sheet)
        $gs.Clear((New-Color '#FFFFFF'))
        $gs.FillRectangle([System.Drawing.SolidBrush]::new((New-Color '#202020')), 520, 0, 240, $sheet.Height)
        $font = [System.Drawing.Font]::new('Segoe UI', 14)
        $row = 0
        foreach ($n in $names) {
            $y = $row * $rowH
            $gs.DrawString($n, $font, [System.Drawing.Brushes]::Black, 20, $y + 6)
            $x = 20
            foreach ($s in $sizes) {
                $bmp = Render $draw[$n] $s
                $gs.DrawImage($bmp, $x, $y + 36)
                if ($s -eq 256) { $bmp.Save((Join-Path $out "$n-256.png"), [System.Drawing.Imaging.ImageFormat]::Png) }
                if ($s -ne 256) { $gs.DrawImage($bmp, 540 + ($sizes.IndexOf($s) - 1) * 70, $y + 120) }
                $x += $s + 24
                $bmp.Dispose()
            }
            $row++
        }
        $gs.Dispose()
        $sheetPath = Join-Path $out 'preview-sheet.png'
        $sheet.Save($sheetPath, [System.Drawing.Imaging.ImageFormat]::Png); $sheet.Dispose()
        [void]$SB.AppendLine("Drafts: $($names -join ', ')")
        [void]$SB.AppendLine("Preview: $sheetPath")
    }
    catch { [void]$SB.AppendLine("ERROR: $($_.Exception.Message) at line $($_.InvocationInfo.ScriptLineNumber)") }
    finally {
        $end = Get-Date
        [void]$SB.AppendLine("[$toolName] END $($end.ToString('s')) DURATION $([int]($end - $start).TotalSeconds)s")
        $SB.ToString()
    }
}
