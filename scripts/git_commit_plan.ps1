#requires -Version 7
<#
  语义化提交计划：一条命令完成 身份配置 / 占位替换 / remote / 8 条逻辑拆分提交
  用法：
    pwsh -File .\scripts\git_commit_plan.ps1 -User <GitHub用户名>
    pwsh -File .\scripts\git_commit_plan.ps1 -User <GitHub用户名> -Email <邮箱>
  说明：
    不传 -Email 时自动用 <用户名>@users.noreply.github.com（GitHub 隐私转发邮箱），避免公开真实邮箱。
#>
param(
  [Parameter(Mandatory = $true)][string]$User,
  [string]$Email,
  [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
  [switch]$SkipPlaceholder
)

$ErrorActionPreference = 'Stop'
$git = 'D:\Git\cmd\git.exe'
if (-not (Test-Path -LiteralPath $git)) { $git = (Get-Command git -ErrorAction Stop).Source }
if (-not $Email) { $Email = "$User@users.noreply.github.com" }

Set-Location -LiteralPath $RepoRoot
Write-Host "git      = $git"
Write-Host "identity = $User <$Email>"

if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) { & $git init -b main | Out-Null }

& $git config core.quotepath false
& $git config core.autocrlf false
& $git config user.name  $User
& $git config user.email $Email
& $git config --get user.name  | ForEach-Object { Write-Host "user.name  = $_" }
& $git config --get user.email | ForEach-Object { Write-Host "user.email = $_" }

# 1) 占位符全局替换（-SkipPlaceholder 时跳过，留待拿到真实账号后单独提交）
$placeholder = '<' + '你的账号' + '>'
$urlAccount  = '(?<=github\.com/)[^/\s`]+(?=/wifi-relay-smt-agent)'
if ($SkipPlaceholder) {
  Write-Host "跳过占位符替换（-SkipPlaceholder）"
} else {
  Get-ChildItem -LiteralPath $RepoRoot -Recurse -File -Include *.md, *.json, *.ps1, *.js |
    Where-Object { $_.FullName -notlike '*\.git\*' } |
    ForEach-Object {
      $t = Get-Content -LiteralPath $_.FullName -Raw -Encoding utf8
      if (-not $t) { return }
      if ($t.Contains($placeholder) -or $t -match $urlAccount) {
        $new = $t -replace [regex]::Escape($placeholder), $User
        $new = $new -replace $urlAccount, $User
        Set-Content -LiteralPath $_.FullName -Value $new -Encoding utf8 -NoNewline
        Write-Host "替换占位符: $($_.Name) -> $User"
      }
    }
}

# 2) remote
$remoteUrl = "https://github.com/$User/wifi-relay-smt-agent.git"
$existing = (& $git remote 2>&1 | Out-String).Trim()
if ($existing -match '^origin$' -or $existing -match "`norigin") {
  & $git remote set-url origin $remoteUrl
  Write-Host "remote origin 已更新为 $remoteUrl"
} else {
  & $git remote add origin $remoteUrl
  Write-Host "remote origin 已添加 $remoteUrl"
}

# 3) 8 条逻辑拆分提交
$commits = @(
  @{ msg = 'chore: 初始化仓库骨架（忽略规则与证据目录占位）'; files = @('.gitignore', 'logs/.gitkeep', 'outputs/.gitkeep') },
  @{ msg = 'docs: 立项稿与提示词合集'; files = @('docs/立项稿.md', 'docs/提示词合集.md') },
  @{ msg = 'feat(case01): 固化 constraint-lock 基线，主控改锁 C82891 并留修订记录'; files = @('cases/case01-wifi-relay-smt/spec.json') },
  @{ msg = 'docs: 补齐 30 件 SMT 物料表与 220V 安全说明'; files = @('docs/smt-bom.md', 'docs/安全说明.md') },
  @{ msg = 'feat(skill): 新增 00_bootstrap/01_place/02_pinmap 阶段脚本'; files = @('skill/agent/00_bootstrap.js', 'skill/agent/01_place.js', 'skill/agent/02_pinmap.js') },
  @{ msg = 'feat(cases): case01 run.ps1 编排与 expected 机器量化断言'; files = @('cases/case01-wifi-relay-smt/run.ps1', 'cases/case01-wifi-relay-smt/expected.json') },
  @{ msg = 'docs: README 流程图、验收表与一键复现文档'; files = @('README.md', 'ACCEPTANCE_TABLE.md', 'REPRODUCE.md') },
  @{ msg = 'chore(scripts): 批量回归 run_all_cases.ps1'; files = @('scripts/run_all_cases.ps1') }
)

foreach ($c in $commits) {
  $added = 0
  foreach ($f in $c.files) {
    $p = Join-Path $RepoRoot $f
    if (-not (Test-Path -LiteralPath $p)) { Write-Host "  [skip] 缺文件 $f"; continue }
    & $git add -- $f
    $added++
  }
  if ($added -eq 0) { Write-Host "  [skip] 本条无文件"; continue }
  $staged = (& $git diff --cached --name-only 2>&1 | Out-String).Trim()
  if (-not $staged) { Write-Host "  [skip] 无暂存内容: $($c.msg)"; continue }
  # 提交信息走 UTF-8 文件，避免中文在 git log 里乱码
  $msgFile = Join-Path $RepoRoot '.git\COMMIT_MSG_TMP'
  [System.IO.File]::WriteAllText($msgFile, $c.msg, (New-Object System.Text.UTF8Encoding($false)))
  & $git commit -F $msgFile | Out-Null
  Remove-Item -LiteralPath $msgFile -Force -ErrorAction SilentlyContinue
  Write-Host "commit -> $($c.msg)"
}

Write-Host ''
Write-Host '===== git log ====='
& $git log --oneline --decorate -12 | Out-String
Write-Host '===== 工作区状态 ====='
& $git status --short --branch | Out-String
