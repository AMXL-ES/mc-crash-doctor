<#
  MC 崩溃诊断器 v1.0（mc-crash-doctor）
  用途：读 Minecraft 服务端日志 / 崩溃报告，给中文结论和修复动作。
  用法：
    .\mc-crash-doctor.ps1 -ServerPath "D:\myserver"
    .\mc-crash-doctor.ps1 -LogPath "D:\myserver\logs\latest.log"
    .\mc-crash-doctor.ps1 -ServerPath "D:\myserver" -Json
  退出码：0 = 没发现致命问题；1 = 发现致命问题；2 = 输入无效
#>
[CmdletBinding()]
param(
    [string]$ServerPath = '',
    [string]$LogPath = '',
    [string]$OutFile = '',
    [switch]$Json
)

$ErrorActionPreference = 'Continue'
$script:Version = '1.1'

function Get-TextFromFile {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -eq 0) { return '' }
    $offset = 0
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) { $offset = 3 }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $text = $utf8.GetString($bytes, $offset, $bytes.Length - $offset)
    $bad = ([regex]::Matches($text, '\uFFFD')).Count
    $limit = [math]::Max(3, [int]($text.Length / 200))
    if ($bad -gt $limit) {
        try {
            $gbk = [System.Text.Encoding]::GetEncoding(936)
            $text = $gbk.GetString($bytes, $offset, $bytes.Length - $offset)
        } catch { }
    }
    return $text
}

function Get-Rules {
    $rules = @()

    $rules += [pscustomobject]@{
        Id = 'java-version'; Level = '致命'; Title = 'Java 版本不对（最常见）'
        Regex = 'UnsupportedClassVersionError|has been compiled by a more recent version|class file version'
        Advice = '服务端要的 Java 比你现在跑的新。对照：1.20.5+ 用 Java 21；1.18–1.20.4 用 Java 17；1.16.5 及更早用 Java 8/11。装对应 JDK，改启动脚本里的 java 路径。'
    }
    $rules += [pscustomobject]@{
        Id = 'oom'; Level = '致命'; Title = '内存不够'
        Regex = 'OutOfMemoryError|GC overhead limit exceeded|Java heap space|Metaspace'
        Advice = '把 -Xmx 调大（整合包至少 4G，大包 6–8G），同时确认启动脚本别把 -Xmx 写得比物理内存还大；还在 GC 里转就换 Aikar 参数。'
    }
    $rules += [pscustomobject]@{
        Id = 'eula'; Level = '致命'; Title = '没同意 EULA'
        Regex = 'You need to agree to the EULA|eula\.txt'
        Advice = '打开服务端目录的 eula.txt，把 eula=false 改成 eula=true，保存后重启。'
    }
    $rules += [pscustomobject]@{
        Id = 'port'; Level = '致命'; Title = '端口被占用'
        Regex = 'FAILED TO BIND TO PORT|Address already in use|bind.*in use'
        Advice = '25565 已被别的进程占用：先关掉旧服务端进程（任务管理器里找 java.exe），或在 server.properties 里换 server-port。'
    }
    $rules += [pscustomobject]@{
        Id = 'missing-dep'; Level = '致命'; Title = '模组缺前置依赖'
        Regex = 'Missing or unsupported mandatory dependencies|requires .{0,80}which is missing|Missing dependencies|requires .{0,40} version'
        Advice = '日志里会点名缺哪个前置（常见：Fabric API、Architectury API、GeckoLib）。把缺的 jar 放进 mods/，注意版本要和加载器、MC 版本一致。'
    }
    $rules += [pscustomobject]@{
        Id = 'loader-mismatch'; Level = '致命'; Title = '模组与加载器/版本不匹配'
        Regex = 'Incompatible mod set|NoSuchMethodError|NoClassDefFoundError|IncompatibleModSetException'
        Advice = '同一个 jar 不是给这个 MC 版本或加载器编译的。把报错里点名的模组删掉，换成对应的版本；一次只换一个，便于定位。'
    }
    $rules += [pscustomobject]@{
        Id = 'mixin'; Level = '警告'; Title = 'Mixin 注入失败'
        Regex = 'Mixin apply failed|Mixin transformation of|mixin\.injection'
        Advice = '通常是模组之间抢同一个方法。先看报错里的两个模组名，删掉其中一个；或把加载器（Fabric/Forge）升到模组要求的版本。'
    }
    $rules += [pscustomobject]@{
        Id = 'world-corrupt'; Level = '警告'; Title = '世界/区块可能损坏'
        Regex = 'Chunk file at .{0,80} is missing|Failed to load chunk|Region file .{0,80} is|world .{0,40}corrupt|Corrupted world|world.*corrupt'
        Advice = '先从 backups/ 恢复最近的备份。没有备份就先把世界复制一份再动，别在原文件上修。'
    }
    $rules += [pscustomobject]@{
        Id = 'permission'; Level = '警告'; Title = '文件权限被拒'
        Regex = 'AccessDeniedException|Permission denied|PermissionError'
        Advice = '服务端没有读写权限：别放在 C:\Program Files 或带管理员限制的目录，换到 D:\ 下一个普通文件夹再启动。'
    }
    $rules += [pscustomobject]@{
        Id = 'config'; Level = '警告'; Title = '配置文件写错'
        Regex = 'Invalid .{0,40} in server\.properties|Invalid escape sequence|Failed to load properties'
        Advice = 'server.properties 里有一行格式不对（常见：路径里的反斜杠没转义）。按报错行号改，或删掉这行用默认值。'
    }
    $rules += [pscustomobject]@{
        Id = 'lag'; Level = '提示'; Title = '服务器跟不上了（卡顿）'
        Regex = "Can't keep up|Running .{0,20}ticks behind|Overloaded"
        Advice = '不是崩溃，是性能不够：降 view-distance、关掉耗性能插件、给 JVM 换 Aikar 参数，内存调到 4G 以上。'
    }
    $rules += [pscustomobject]@{
        Id = 'download'; Level = '警告'; Title = '下载依赖失败'
        Regex = 'Unable to access|Failed to download|Connection refused|UnknownHostException|SocketTimeoutException'
        Advice = '第一次启动要联网下库。国内网络常连不上 Mojang：换镜像或挂代理后重试，别反复删文件。'
    }
    $rules += [pscustomobject]@{
        Id = 'plugin-load'; Level = '警告'; Title = '插件加载失败'
        Regex = "Could not load 'plugins|Failed to load plugin|Unable to load plugin|Unknown plugin"
        Advice = '看报错里的插件名，先单独移除它启动一次；确认能起来再逐个加回，找出那一个。'
    }
    $rules += [pscustomobject]@{
        Id = 'glfw'; Level = '致命'; Title = '显卡/驱动层起不来窗口'
        Regex = 'GLFW error|Failed to create window|Could not create window|WGL context|OpenGL .{0,30}failed'
        Advice = '先更新显卡驱动；笔记本双显卡要在驱动面板里强制用独显跑 java.exe；集显太老就把渲染距离和光影关掉。'
    }
    $rules += [pscustomobject]@{
        Id = 'lwjgl'; Level = '致命'; Title = 'LWJGL / 本机运行库缺失或位数不对'
        Regex = 'UnsatisfiedLinkError|no lwjgl in java\.library\.path|lwjgl .{0,40}not found'
        Advice = '启动器给的 Java 位数（32/64）不对，或运行库缺失。换启动器自带的 64 位 Java 21/17 试一次。'
    }
    $rules += [pscustomobject]@{
        Id = 'invalid-mod'; Level = '警告'; Title = 'mods 目录里有坏文件'
        Regex = 'Invalid mod file|not a valid mod file|Failed to load mod|ZipException'
        Advice = 'mods 里有下载不完整或放错版本的 jar。先只留整合包自带的那几个启动一次，再逐个加回去。'
    }
    $rules += [pscustomobject]@{
        Id = 'version'; Level = '致命'; Title = '服务端与客户端/插件版本不兼容'
        Regex = 'not compatible with this server|This server is not compatible|requires Minecraft .{0,20} but'
        Advice = '服务端核心、插件、模组三者的 MC 版本必须对齐。先确认服务端版本，再换插件/模组。'
    }
    $rules += [pscustomobject]@{
        Id = 'exception'; Level = '提示'; Title = '有未分类异常'
        Regex = 'Exception in thread|Exception caught|java\.lang\.\w+Exception'
        Advice = '把这条异常前后的 20 行一起发出来（连同 Caused by），单看一行没法定位。'
    }
    return $rules
}

function Find-LogTarget {
    param([string]$ServerPath, [string]$LogPath)
    if ($LogPath -ne '') {
        if (Test-Path -LiteralPath $LogPath) { return (Resolve-Path -LiteralPath $LogPath).Path }
        return ''
    }
    if ($ServerPath -eq '') {
        $mc = Join-Path $env:APPDATA '.minecraft\logs\latest.log'
        if (Test-Path -LiteralPath $mc) { return (Resolve-Path -LiteralPath $mc).Path }
        return ''
    }
    $candidates = @(
        (Join-Path $ServerPath 'logs\latest.log'),
        (Join-Path $ServerPath 'server\logs\latest.log')
    )
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return (Resolve-Path -LiteralPath $c).Path } }
    $found = Get-ChildItem -LiteralPath $ServerPath -Recurse -Filter 'latest.log' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($found) { return $found.FullName }
    return ''
}

function Get-CrashReport {
    param([string]$ServerPath)
    if ($ServerPath -eq '') { $ServerPath = Join-Path $env:APPDATA '.minecraft' }
    if (-not (Test-Path -LiteralPath $ServerPath)) { return $null }
    $rep = Get-ChildItem -LiteralPath $ServerPath -Recurse -Filter 'crash-*.txt' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $rep) { return $null }
    $text = Get-TextFromFile -Path $rep.FullName
    $desc = ''
    $line = ($text -split "`n") | Where-Object { $_ -match '^Description:' } | Select-Object -First 1
    if ($line) { $desc = $line.Trim() }
    return [pscustomobject]@{ Path = $rep.FullName; Description = $desc; Time = $rep.LastWriteTime }
}

function Get-ServerInfo {
    param([string[]]$Lines)
    $info = [pscustomobject]@{ Kind = '未知'; Version = '未知'; Java = '未知' }
    $joined = $Lines -join "`n"
    if ($joined -match 'This server is running (Paper|Purpur|Folia|Spigot)') { $info.Kind = $Matches[1] }
    elseif ($joined -match 'Loading Minecraft (\S+) with (Fabric|Forge|NeoForge)') { $info.Kind = $Matches[2] }
    elseif ($joined -match 'Starting minecraft server version (\S+)') { $info.Kind = '原版' }
    if ($joined -match 'Starting minecraft server version (\S+)') { $info.Version = $Matches[1] }
    elseif ($joined -match 'Loading Minecraft (\S+)') { $info.Version = $Matches[1] }
    if ($joined -match 'Java is (\S+),') { $info.Java = $Matches[1] }
    elseif ($joined -match 'java version "([^"]+)"') { $info.Java = $Matches[1] }
    return $info
}

# ---------- 主流程 ----------
if ($ServerPath -ne '' -and -not (Test-Path -LiteralPath $ServerPath)) {
    Write-Host "找不到目录：$ServerPath" -ForegroundColor Red
    exit 2
}
$logFile = Find-LogTarget -ServerPath $ServerPath -LogPath $LogPath
if ($logFile -eq '') {
    Write-Host '找不到日志。请用 -LogPath 直接指定 latest.log 的完整路径，或用 -ServerPath 指向服务端根目录。' -ForegroundColor Red
    exit 2
}

$text = Get-TextFromFile -Path $logFile
$lines = @($text -split "`r?`n")
$info = Get-ServerInfo -Lines $lines
$isClient = ($text -match 'Setting user:|Launching Minecraft|BEGIN ERROR REPORT|LWJGL Version')
if ($isClient -and $info.Kind -eq '未知') { $info.Kind = '客户端（.minecraft）' }
$crash = Get-CrashReport -ServerPath $ServerPath

$rules = Get-Rules
$hits = @()
foreach ($rule in $rules) {
    $samples = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $rule.Regex) {
            $s = $lines[$i].Trim()
            if ($s.Length -gt 220) { $s = $s.Substring(0, 220) + '...' }
            $samples += "第 $($i + 1) 行：$s"
            if ($samples.Count -ge 3) { break }
        }
    }
    if ($samples.Count -gt 0) {
        $hits += [pscustomobject]@{
            Id = $rule.Id; Level = $rule.Level; Title = $rule.Title
            Advice = $rule.Advice; Samples = $samples
        }
    }
}

$order = @{ '致命' = 0; '警告' = 1; '提示' = 2 }
$hits = @($hits | Sort-Object @{ Expression = { $order[$_.Level] } }, @{ Expression = { $_.Title } })
$critical = @($hits | Where-Object { $_.Level -eq '致命' }).Count

$result = [pscustomobject]@{
    Tool = "MC 崩溃诊断器 v$($script:Version)"
    LogFile = $logFile
    LogSizeKB = [math]::Round((Get-Item -LiteralPath $logFile).Length / 1KB, 1)
    LineCount = $lines.Count
    Server = $info
    CrashReport = $crash
    Hits = $hits
    CriticalCount = $critical
    Verdict = $(if ($critical -gt 0) { '发现致命问题，按下面第 1 条先改' } elseif ($hits.Count -gt 0) { '没有致命错误，但有需要处理的异常' } else { '日志里没匹配到已知问题类型' })
}

if ($Json.IsPresent) {
    $jsonText = $result | ConvertTo-Json -Depth 6
    if ($OutFile -ne '') { [System.IO.File]::WriteAllText($OutFile, $jsonText, (New-Object System.Text.UTF8Encoding($false))) } else { $jsonText }
} else {
    $sep = '=' * 52
    $thumb = '-' * 52
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($sep)
    $out.Add(" $($result.Tool)")
    $out.Add($sep)
    $out.Add("日志文件   : $($result.LogFile)")
    $out.Add("日志大小   : $($result.LogSizeKB) KB / $($result.LineCount) 行")
    $out.Add("服务端类型 : $($info.Kind)    版本 : $($info.Version)    Java : $($info.Java)")
    if ($crash) {
        $out.Add("崩溃报告   : $($crash.Path)")
        if ($crash.Description -ne '') { $out.Add("崩溃描述   : $($crash.Description)") }
    }
    $out.Add($thumb)
    $out.Add("【结论】$($result.Verdict)")
    if ($hits.Count -eq 0) {
        $out.Add('')
        $out.Add('看一下日志最后 30 行是不是还在启动中，或者把日志发给人看。')
    }
    for ($i = 0; $i -lt $hits.Count; $i++) {
        $h = $hits[$i]
        $out.Add('')
        $out.Add("$($i + 1). [$($h.Level)] $($h.Title)")
        foreach ($s in $h.Samples) { $out.Add("   证据 · $s") }
        $out.Add("   建议 · $($h.Advice)")
    }
    $out.Add('')
    $out.Add($thumb)
    $text2 = ($out -join [Environment]::NewLine)
    if ($OutFile -ne '') {
        [System.IO.File]::WriteAllText($OutFile, $text2, (New-Object System.Text.UTF8Encoding($true)))
        Write-Host "报告已写入：$OutFile"
    } else {
        Write-Host $text2
    }
}

if ($critical -gt 0) { exit 1 } else { exit 0 }
