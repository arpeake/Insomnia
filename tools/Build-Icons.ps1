& {
    # Builds assets\insomnia.ico (app + active tray) and assets\insomnia-paused.ico (paused tray).
    # Sizes 16-256. 256 is PNG-compressed; smaller sizes are 32-bit DIB for widest compatibility.
    $ErrorActionPreference = 'Stop'
    $toolName = 'Build-Icons'
    $SB = [System.Text.StringBuilder]::new()
    $start = Get-Date
    [void]$SB.AppendLine("[$toolName] START $($start.ToString('s')) HOST $env:COMPUTERNAME USER $env:USERNAME")
    try {
        Add-Type -AssemblyName System.Drawing
        $root = Split-Path -Parent $PSScriptRoot
        $assets = Join-Path $root 'assets'
        New-Item -ItemType Directory -Force $assets | Out-Null

        function New-Color([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }
        function New-RoundRect([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
            $p = [System.Drawing.Drawing2D.GraphicsPath]::new(); $d = $r * 2
            $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
            $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
            $p.CloseFigure(); $p
        }
        function Add-Background($g, [int]$S, [string]$top, [string]$bottom) {
            $rect = [System.Drawing.RectangleF]::new(0, 0, $S, $S)
            $bg = New-RoundRect ($S * 0.03) ($S * 0.03) ($S * 0.94) ($S * 0.94) ($S * 0.2)
            $br = [System.Drawing.Drawing2D.LinearGradientBrush]::new($rect, (New-Color $top), (New-Color $bottom), 60)
            $g.FillPath($br, $bg); $br.Dispose(); $bg.Dispose()
        }
        function Get-EyePath([int]$S) {
            $eye = [System.Drawing.Drawing2D.GraphicsPath]::new()
            $eye.AddBezier($S * 0.12, $S * 0.5, $S * 0.32, $S * 0.18, $S * 0.68, $S * 0.18, $S * 0.88, $S * 0.5)
            $eye.AddBezier($S * 0.88, $S * 0.5, $S * 0.68, $S * 0.82, $S * 0.32, $S * 0.82, $S * 0.12, $S * 0.5)
            $eye.CloseFigure(); $eye
        }

        $drawActive = {
            param($g, $S)
            Add-Background $g $S '#24376B' '#0B1226'
            $eye = Get-EyePath $S
            $w = [System.Drawing.SolidBrush]::new((New-Color '#F4F6FB'))
            $g.FillPath($w, $eye); $g.SetClip($eye)
            $b = [System.Drawing.SolidBrush]::new((New-Color '#F7C948'))
            $g.FillEllipse($b, $S * 0.32, $S * 0.32, $S * 0.36, $S * 0.36)
            $n = [System.Drawing.SolidBrush]::new((New-Color '#0B1226'))
            $g.FillEllipse($n, $S * 0.42, $S * 0.42, $S * 0.16, $S * 0.16)
            $g.FillEllipse($w, $S * 0.52, $S * 0.40, $S * 0.06, $S * 0.06)
            $g.ResetClip(); $w.Dispose(); $b.Dispose(); $n.Dispose(); $eye.Dispose()
        }
        $drawPaused = {
            # Closed eye: lower lid curve with lashes, muted colors
            param($g, $S)
            Add-Background $g $S '#3A4150' '#1C2029'
            $pen = [System.Drawing.Pen]::new((New-Color '#C9CED8'), $S * 0.075)
            $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
            $g.DrawBezier($pen, $S * 0.14, $S * 0.44, $S * 0.32, $S * 0.70, $S * 0.68, $S * 0.70, $S * 0.86, $S * 0.44)
            $lash = [System.Drawing.Pen]::new((New-Color '#C9CED8'), $S * 0.06)
            $lash.StartCap = 'Round'; $lash.EndCap = 'Round'
            $g.DrawLine($lash, $S * 0.30, $S * 0.62, $S * 0.24, $S * 0.74)
            $g.DrawLine($lash, $S * 0.50, $S * 0.67, $S * 0.50, $S * 0.80)
            $g.DrawLine($lash, $S * 0.70, $S * 0.62, $S * 0.76, $S * 0.74)
            $pen.Dispose(); $lash.Dispose()
        }

        function Render($block, [int]$size) {
            $S = 1024
            $big = [System.Drawing.Bitmap]::new($S, $S)
            $g = [System.Drawing.Graphics]::FromImage($big)
            $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
            & $block $g $S; $g.Dispose()
            $small = [System.Drawing.Bitmap]::new($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $g2 = [System.Drawing.Graphics]::FromImage($small)
            $g2.InterpolationMode = 'HighQualityBicubic'; $g2.PixelOffsetMode = 'HighQuality'
            $g2.DrawImage($big, 0, 0, $size, $size); $g2.Dispose(); $big.Dispose()
            $small
        }
        function Get-DibBytes([System.Drawing.Bitmap]$bmp) {
            $n = $bmp.Width
            $ms = [System.IO.MemoryStream]::new(); $bw = [System.IO.BinaryWriter]::new($ms)
            $bw.Write([int]40); $bw.Write([int]$n); $bw.Write([int]($n * 2)); $bw.Write([int16]1); $bw.Write([int16]32)
            $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0)
            for ($y = $n - 1; $y -ge 0; $y--) {
                for ($x = 0; $x -lt $n; $x++) {
                    $c = $bmp.GetPixel($x, $y)
                    $bw.Write([byte]$c.B); $bw.Write([byte]$c.G); $bw.Write([byte]$c.R); $bw.Write([byte]$c.A)
                }
            }
            $maskRow = [int]([Math]::Ceiling($n / 32.0) * 4)
            $bw.Write([byte[]]::new($maskRow * $n))
            $bw.Flush(); ,$ms.ToArray()
        }
        function Write-Ico($block, [string]$path, [int[]]$sizes) {
            $images = foreach ($s in $sizes) {
                $bmp = Render $block $s
                if ($s -ge 256) {
                    $ms = [System.IO.MemoryStream]::new(); $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $data = $ms.ToArray()
                } else { $data = Get-DibBytes $bmp }
                $bmp.Dispose()
                [pscustomobject]@{ Size = $s; Data = [byte[]]$data }
            }
            $fs = [System.IO.File]::Create($path); $bw = [System.IO.BinaryWriter]::new($fs)
            $bw.Write([int16]0); $bw.Write([int16]1); $bw.Write([int16]$images.Count)
            $offset = 6 + 16 * $images.Count
            foreach ($i in $images) {
                $d = if ($i.Size -ge 256) { 0 } else { $i.Size }
                $bw.Write([byte]$d); $bw.Write([byte]$d); $bw.Write([byte]0); $bw.Write([byte]0)
                $bw.Write([int16]1); $bw.Write([int16]32); $bw.Write([int]$i.Data.Length); $bw.Write([int]$offset)
                $offset += $i.Data.Length
            }
            foreach ($i in $images) { $bw.Write([byte[]]$i.Data, 0, $i.Data.Length) }
            $bw.Dispose()
            "$path ($((Get-Item $path).Length) bytes, sizes $($sizes -join ','))"
        }

        $sizes = 16, 20, 24, 32, 40, 48, 64, 128, 256
        [void]$SB.AppendLine((Write-Ico $drawActive (Join-Path $assets 'insomnia.ico') $sizes))
        [void]$SB.AppendLine((Write-Ico $drawPaused (Join-Path $assets 'insomnia-paused.ico') $sizes))

        # Preview: active and paused at 256/48/32/16
        $sheet = [System.Drawing.Bitmap]::new(720, 620)
        $gs = [System.Drawing.Graphics]::FromImage($sheet); $gs.Clear([System.Drawing.Color]::White)
        $gs.FillRectangle([System.Drawing.SolidBrush]::new((New-Color '#202020')), 480, 0, 240, 620)
        $row = 0
        foreach ($b in $drawActive, $drawPaused) {
            $x = 20; $y = 20 + $row * 300
            foreach ($s in 256, 48, 32, 16) {
                $bmp = Render $b $s; $gs.DrawImage($bmp, $x, $y)
                if ($s -lt 256) { $gs.DrawImage($bmp, 500 + (3 - [array]::IndexOf(@(256, 48, 32, 16), $s)) * 0 + ([array]::IndexOf(@(48, 32, 16), $s)) * 70, $y + 100) }
                $x += $s + 24; $bmp.Dispose()
            }
            $row++
        }
        $gs.Dispose()
        $prev = Join-Path $assets 'icon-preview.png'
        $sheet.Save($prev, [System.Drawing.Imaging.ImageFormat]::Png); $sheet.Dispose()
        [void]$SB.AppendLine("Preview: $prev")
    }
    catch { [void]$SB.AppendLine("ERROR: $($_.Exception.Message) at line $($_.InvocationInfo.ScriptLineNumber)") }
    finally {
        $end = Get-Date
        [void]$SB.AppendLine("[$toolName] END $($end.ToString('s')) DURATION $([int]($end - $start).TotalSeconds)s")
        $SB.ToString()
    }
}
