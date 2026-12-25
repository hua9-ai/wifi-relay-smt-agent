# push_to_github.ps1 — 三道闸门后一次性推送（贴完公钥后一条命令搞定）
#
# 用法： pwsh -NoProfile -File .\scripts\push_to_github.ps1
#        pwsh -NoProfile -File .\scripts\push_to_github.ps1 -SkipPublicCheck   # 仓库还是私有、只想先验通道时
#
# 闸门 1：SSH 认证是否已放行（公钥是否已登记到 GitHub 账号）
# 闸门 2：仓库是否已公开（api.github.com 匿名可读；私有仓库会返回 404）
# 闸门 3：远端是否与本地的仓库地址一致，本地工作区是否干净
#
# 三道全过 → git push --force -u origin main → 回读远端分支与提交数复核
# 任一道不过 → 打印缺什么、去哪儿补，直接退出，不写远端。

[CmdletBinding()]
param(
    [string]$RepoDir = 'D:\wifi-relay-smt-agent',
    [string]$Owner   = 'hua9-ai',
    [string]$Repo    = 'wifi-relay-smt-agent',
    [string]$Git     = 'D:\Git\cmd\git.exe',
    [string]$Ssh     = 'C:\Windows\System32\OpenSSH\ssh.exe',
    [switch]$SkipPublicCheck
)

$ErrorActionPreference = 'Stop'
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logFile = Join-Path $RepoDir ('logs\push-' + $stamp + '.log')
$lines = New-Object System.Collections.Generic.List[string]

function Say([string]$s, [string]$color = 'Gray') {
    Write-Host $s -ForegroundColor $color
    $lines.Add($s)
}
function Fail([string]$gate, [string]$why, [string]$fix) {
    Say ''
    Say ("[FAIL] " + $gate + " —— " + $why) 'Red'
    Say ("        解决：" + $fix) 'Yellow'
    Say ''
    Say ("推送未执行。日志：" + $logFile) 'DarkGray'
}

Say ("=== push gate " + $stamp + " ===") 'Cyan'
Say ("仓库目录 : " + $RepoDir)
Say ("远端地址 : git@github.com:" + $Owner + "/" + $Repo + ".git")

if (-not (Test-Path -LiteralPath $RepoDir)) {
    Say ("[FAIL] 仓库目录不存在：" + $RepoDir) 'Red'
    return
}
Push-Location $RepoDir
try {
    # ---------------- 闸门 0：本地状态 ----------------
    $dirty = (& $Git status --short | Out-String).Trim()
    if ($dirty) {
        Fail 'G0 本地工作区' '存在未提交改动' '先 git add -A && git commit，或 git stash，保证推送内容可追溯'
        $dirty | Out-File -FilePath $logFile -Encoding utf8
        return
    }
    $commits = [int](& $Git rev-list --count HEAD)
    $files   = @(& $Git ls-files).Count
    $head    = (& $Git log --oneline -1 | Out-String).Trim()
    Say ("[ OK ] G0 本地状态：干净，提交 " + $commits + " 条，跟踪文件 " + $files + " 个")
    Say ("       HEAD " + $head)

    # ---------------- 闸门 1：SSH 认证 ----------------
    $sshOut = ''
    try {
        $sshOut = (& $Ssh -o BatchMode=yes -o ConnectTimeout=15 -T 'git@github.com' 2>&1 | Out-String)
    } catch { $sshOut = [string]$_ }
    $authOk = $sshOut -match ('Hi ' + [regex]::Escape($Owner) + '!')
    if (-not $authOk) {
        $firstLine = ($sshOut -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
        Fail 'G1 SSH 认证' ('未通过，GitHub 回复：' + $firstLine.Trim()) `
            ('把公钥登记到 https://github.com/settings/keys（Authentication Key），公钥正文见本脚本尾部注释')
        Say ("       ssh 原文：" + ($sshOut -replace "`r?`n", ' | ').Trim()) 'DarkGray'
        $sshOut | Out-File -FilePath $logFile -Encoding utf8
        return
    }
    Say ("[ OK ] G1 SSH 认证：已以 " + $Owner + " 身份通过")

    # ---------------- 闸门 2：仓库可见性 ----------------
    if (-not $SkipPublicCheck) {
        $apiUrl = 'https://api.github.com/repos/' + $Owner + '/' + $Repo
        $isPublic = $false; $apiNote = ''
        try {
            $r = Invoke-WebRequest -Uri $apiUrl -Headers @{ 'User-Agent' = 'wifi-relay-smt-agent-push' } -TimeoutSec 20
            $meta = $r.Content | ConvertFrom-Json
            $isPublic = -not $meta.private
            $apiNote = 'HTTP ' + $r.StatusCode + '，private=' + $meta.private + '，default_branch=' + $meta.default_branch
        } catch {
            if ($_.Exception.Response -and $_.Exception.Response.StatusCode.value__ -eq 404) {
                $apiNote = 'HTTP 404（匿名读不到 → 仓库仍是私有）'
            } else {
                $apiNote = 'API 探测失败：' + $_.Exception.Message
            }
        }
        Say ("       可见性探测：" + $apiNote) 'DarkGray'
        if (-not $isPublic) {
            Fail 'G2 仓库可见性' '仓库当前仍是私有，赛事要求公开仓库' `
                ('浏览器打开 https://github.com/' + $Owner + '/' + $Repo + '/settings → Danger Zone → Change repository visibility → Make public')
            return
        }
        Say '[ OK ] G2 仓库可见性：公开'
    } else {
        Say '[SKIP] G2 仓库可见性：本次跳过（-SkipPublicCheck）' 'DarkGray'
    }

    # ---------------- 闸门 3：远端地址一致 ----------------
    $url = (& $Git remote get-url origin | Out-String).Trim()
    $expect = 'git@github.com:' + $Owner + '/' + $Repo + '.git'
    if ($url -ne $expect) {
        Fail 'G3 远端地址' ('origin = ' + $url + '，期望 ' + $expect) ('git remote set-url origin ' + $expect)
        return
    }
    Say '[ OK ] G3 远端地址：与目标仓库一致'

    # ---------------- 推送 ----------------
    Say ''
    Say '=== 三道闸门全过，开始推送 ===' 'Cyan'
    $pushOut = (& $Git -c pack.threads=1 -c pack.windowMemory=64m -c pack.window=10 -c pack.deltaCacheSize=32m push --force -u origin main 2>&1 | Out-String)
    Say ($pushOut.Trim()) 'Gray'
    $pushCode = $LASTEXITCODE
    $pushOut | Out-File -FilePath $logFile -Encoding utf8 -Append
    if ($pushCode -ne 0) {
        Say ("[FAIL] push 退出码 " + $pushCode + "，见上方输出；日志：" + $logFile) 'Red'
        return
    }

    # ---------------- 回读复核 ----------------
    Say ''
    Say '=== 远端回读复核 ===' 'Cyan'
    # fetch 后用 rev-parse 取远端指针（ls-remote 输出的分隔符在不同 locale 下会丢，故不用它）
    & $Git fetch origin --quiet 2>&1 | Out-Null
    $lsOut = (& $Git ls-remote origin refs/heads/main 2>&1 | Out-String)
    $localSha  = (& $Git rev-parse HEAD | Out-String).Trim()
    $remoteSha = (& $Git rev-parse origin/main 2>&1 | Out-String).Trim()
    Say ("本地 main  : " + $localSha)
    Say ("远端 main  : " + $remoteSha)
    if ($remoteSha -eq $localSha) { Say '[ OK ] 远端 main 与本地一致' 'Green' }
    else { Say '[WARN] 远端 main 与本地不一致，请检查' 'Yellow' }

    $remoteCount = [int](& $Git rev-list --count ('origin/main'))  
    Say ("远端提交数 : " + $remoteCount + "（本地 " + $commits + "）")
    if ($remoteCount -eq $commits) { Say '[ OK ] 提交历史已完整同步' 'Green' }

    try {
        $meta2 = ((Invoke-WebRequest -Uri ('https://api.github.com/repos/' + $Owner + '/' + $Repo) -Headers @{ 'User-Agent' = 'wifi-relay-smt-agent-push' } -TimeoutSec 20).Content | ConvertFrom-Json)
        Say ("仓库状态   : public=" + (-not $meta2.private) + " default_branch=" + $meta2.default_branch + " size=" + $meta2.size + "KB  url=" + $meta2.html_url) 'Green'
    } catch { Say ('API 复核跳过：' + $_.Exception.Message) 'DarkGray' }

    Say ''
    Say '推送完成。接下来：录 D3 演示视频 → 回填 README 第四节 → 验收表 D3 置 PASS → git add/commit/push。' 'Green'
    Say ("日志：" + $logFile) 'DarkGray'
} finally {
    Pop-Location
}

# ================= 公钥正文（登记用，2026-12-25 已登记并实测通过） =================
# ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPPIxpfldg//vpd0Nvm7RdFzj9dtVa45maycX3a4y+qH hua9-ai-wifi-relay-smt-agent
# 指纹：SHA256:k74gTK1pIJg1JDQc6rb9h81Lhx+G3MrEUJFl0oMtIJQ
# 私钥：C:\Users\32108\.ssh\id_ed25519_github_np（无口令；~/.ssh/config 已为 github.com 指定该 key）
# 备注：早前生成的 id_ed25519_github 带口令，BatchMode 下无法签名，已改用无口令这把；旧公钥仍在账号里但不再使用。
