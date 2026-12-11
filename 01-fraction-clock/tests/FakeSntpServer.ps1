# 01-fraction-clock/tests/FakeSntpServer.ps1
# Loopback UDP fake SNTP server for offline tests in Windows PowerShell 5.1 and pwsh 7.
# Strictly 7-bit ASCII.

function Start-FakeSntpServer {
    <# Starts a background 127.0.0.1 UDP SNTP responder on an ephemeral port. #>
    param(
        [ValidateSet('Normal', 'KodRate', 'Timeout', 'Leap3')][string]$Mode = 'Normal',
        [int]$Stratum = 2,
        [string]$RefId = '198.51.100.1',
        [double]$OffsetSeconds = 0.0,
        [double]$RootDelaySeconds = 0.004,
        [double]$RootDispersionSeconds = 0.002,
        [int]$Precision = -20,
        [string]$KissCode = 'RATE',
        [int]$LeapIndicator = 0,
        [int]$DwellMs = 0,
        $BaseUtc = $null,
        [double]$OneWayDelayMs = 0.0,
        [double]$ServerProcMs = 0.0
    )

    $localEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Loopback, 0)
    $udp = New-Object System.Net.Sockets.UdpClient($localEp)
    $udp.Client.ReceiveTimeout = 100
    $port = ([System.Net.IPEndPoint]$udp.Client.LocalEndPoint).Port

    $effStratum = $Stratum
    $effLeap = $LeapIndicator
    if ($Mode -eq 'Leap3') {
        $effLeap = 3
        if ($PSBoundParameters.ContainsKey('Stratum') -eq $false) {
            $effStratum = 16
        }
    } elseif ($Mode -eq 'KodRate') {
        $effLeap = 3
        $effStratum = 0
    }

    $ready = New-Object System.Threading.ManualResetEventSlim($false)
    $state = [hashtable]::Synchronized(@{
        Stop                  = $false
        RequestCount          = 0
        LastError             = $null
        Udp                   = $udp
        Ready                 = $ready
        Mode                  = $Mode
        Stratum               = $effStratum
        RefId                 = $RefId
        OffsetSeconds         = $OffsetSeconds
        RootDelaySeconds      = $RootDelaySeconds
        RootDispersionSeconds = $RootDispersionSeconds
        Precision             = $Precision
        KissCode              = $KissCode
        LeapIndicator         = $effLeap
        DwellMs               = $DwellMs
        BaseUtc               = $BaseUtc
        OneWayDelayMs         = $OneWayDelayMs
        ServerProcMs          = $ServerProcMs
    })

    $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $rs.Open()
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs

    $workerScript = {
        param($S)
        $epoch = New-Object DateTime(1900, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)

        function Write-NtpTs {
            param([byte[]]$Buf, [int]$Offset, [DateTime]$Utc)
            $ticks = ($Utc.ToUniversalTime() - $epoch).Ticks
            $secInt = [int64][Math]::Floor($ticks / 10000000L)
            $rem = $ticks - ($secInt * 10000000L)
            $fracInt = [int64][Math]::Round(($rem * 4294967296.0) / 10000000.0)
            if ($fracInt -ge 4294967296L) {
                $secInt += 1L
                $fracInt = 0L
            }
            $sec = [uint32]$secInt
            $frac = [uint32]$fracInt
            $Buf[$Offset]     = [byte](($sec -shr 24) -band 0xFF)
            $Buf[$Offset + 1] = [byte](($sec -shr 16) -band 0xFF)
            $Buf[$Offset + 2] = [byte](($sec -shr 8) -band 0xFF)
            $Buf[$Offset + 3] = [byte]($sec -band 0xFF)
            $Buf[$Offset + 4] = [byte](($frac -shr 24) -band 0xFF)
            $Buf[$Offset + 5] = [byte](($frac -shr 16) -band 0xFF)
            $Buf[$Offset + 6] = [byte](($frac -shr 8) -band 0xFF)
            $Buf[$Offset + 7] = [byte]($frac -band 0xFF)
        }

        function Write-NtpShort {
            param([byte[]]$Buf, [int]$Offset, [double]$Seconds, [bool]$IsUnsigned)
            $scaled = [int64][Math]::Round($Seconds * 65536.0)
            if ($IsUnsigned) {
                if ($scaled -lt 0) { $scaled = 0L }
                [uint32]$u = [uint32]$scaled
            } else {
                [uint32]$u = [System.BitConverter]::ToUInt32([System.BitConverter]::GetBytes([int32]$scaled), 0)
            }
            $Buf[$Offset]     = [byte](($u -shr 24) -band 0xFF)
            $Buf[$Offset + 1] = [byte](($u -shr 16) -band 0xFF)
            $Buf[$Offset + 2] = [byte](($u -shr 8) -band 0xFF)
            $Buf[$Offset + 3] = [byte]($u -band 0xFF)
        }

        if ($null -ne $S.Ready) {
            $S.Ready.Set()
        }

        while (-not $S.Stop) {
            $remote = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
            $req = $null
            try {
                $req = $S.Udp.Receive([ref]$remote)
            } catch [System.Net.Sockets.SocketException] {
                if ($_.Exception.SocketErrorCode -eq [System.Net.Sockets.SocketError]::TimedOut) {
                    continue
                }
                if (-not $S.Stop) { $S.LastError = $_.Exception.Message }
                break
            } catch [System.ObjectDisposedException] {
                break
            } catch {
                if (-not $S.Stop) { $S.LastError = $_.Exception.Message }
                break
            }

            if ($null -eq $req -or $req.Length -lt 48) { continue }
            $S.RequestCount = [int]$S.RequestCount + 1

            if ($S.Mode -eq 'Timeout') {
                continue
            }

            if ($null -ne $S.BaseUtc) {
                $t2 = ([DateTime]$S.BaseUtc).ToUniversalTime().AddMilliseconds([double]$S.OneWayDelayMs).AddSeconds([double]$S.OffsetSeconds)
                $t3 = $t2.AddMilliseconds([double]$S.ServerProcMs)
            } else {
                $t2 = ([DateTime]::UtcNow).AddSeconds([double]$S.OffsetSeconds)
                if ([int]$S.DwellMs -gt 0) {
                    [System.Threading.Thread]::Sleep([int]$S.DwellMs)
                }
                $t3 = ([DateTime]::UtcNow).AddSeconds([double]$S.OffsetSeconds)
            }

            $resp = New-Object byte[] 48
            $li = [int]$S.LeapIndicator -band 0x3
            $resp[0] = [byte](($li -shl 6) -bor (4 -shl 3) -bor 4)
            $resp[1] = [byte]([int]$S.Stratum -band 0xFF)
            $resp[2] = [byte]4
            $precInt = [int]$S.Precision
            $resp[3] = if ($precInt -lt 0) { [byte](256 + $precInt) } else { [byte]$precInt }

            Write-NtpShort -Buf $resp -Offset 4 -Seconds ([double]$S.RootDelaySeconds) -IsUnsigned $false
            Write-NtpShort -Buf $resp -Offset 8 -Seconds ([double]$S.RootDispersionSeconds) -IsUnsigned $true

            if ($S.Mode -eq 'KodRate') {
                $kiss = ([string]$S.KissCode).PadRight(4, [char]0)
                for ($i = 0; $i -lt 4; $i++) {
                    $resp[12 + $i] = [byte][char]$kiss[$i]
                }
            } elseif ([int]$S.Stratum -eq 1) {
                $rid = ([string]$S.RefId).PadRight(4, [char]0)
                for ($i = 0; $i -lt 4; $i++) {
                    $resp[12 + $i] = [byte][char]$rid[$i]
                }
            } else {
                $refIp = $null
                if ([System.Net.IPAddress]::TryParse([string]$S.RefId, [ref]$refIp) -and
                    $refIp.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
                    $ipBytes = $refIp.GetAddressBytes()
                    [Array]::Copy($ipBytes, 0, $resp, 12, 4)
                } else {
                    $rid = ([string]$S.RefId).PadRight(4, [char]0)
                    for ($i = 0; $i -lt 4; $i++) {
                        $resp[12 + $i] = [byte][char]$rid[$i]
                    }
                }
            }

            Write-NtpTs -Buf $resp -Offset 16 -Utc $t2
            [Array]::Copy($req, 40, $resp, 24, 8)
            Write-NtpTs -Buf $resp -Offset 32 -Utc $t2
            Write-NtpTs -Buf $resp -Offset 40 -Utc $t3

            try {
                [void]$S.Udp.Send($resp, $resp.Length, $remote)
            } catch {
                if (-not $S.Stop) { $S.LastError = $_.Exception.Message }
            }
        }
    }

    [void]$ps.AddScript($workerScript).AddArgument($state)
    $handle = $ps.BeginInvoke()
    [void]$ready.Wait(5000)

    return [ordered]@{
        Port       = $port
        State      = $state
        PowerShell = $ps
        Runspace   = $rs
        Handle     = $handle
    }
}

function Stop-FakeSntpServer {
    <# Stops and disposes a FakeSntpServer background responder cleanly. #>
    param($Server)
    if ($null -eq $Server) { return }
    try { $Server.State.Stop = $true } catch {}
    try { if ($null -ne $Server.State.Udp) { $Server.State.Udp.Close() } } catch {}
    try {
        if ($null -ne $Server.PowerShell -and $null -ne $Server.Handle) {
            [void]$Server.PowerShell.EndInvoke($Server.Handle)
        }
    } catch {}
    try { if ($null -ne $Server.State.Udp) { $Server.State.Udp.Dispose() } } catch {}
    try { if ($null -ne $Server.State.Ready) { $Server.State.Ready.Dispose() } } catch {}
    try { if ($null -ne $Server.PowerShell) { $Server.PowerShell.Dispose() } } catch {}
    try { if ($null -ne $Server.Runspace) { $Server.Runspace.Close(); $Server.Runspace.Dispose() } } catch {}
}
