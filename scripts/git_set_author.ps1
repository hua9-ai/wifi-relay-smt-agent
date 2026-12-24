#requires -Version 7
<#
  拿到真实 GitHub 账号后，一条命令做三件事：
    1) 写入真实身份（user.name / user.email）
    2) 把 README / REPRODUCE 里的 hua9-ai 换成真账号，并单独提交
    3) 把已有 9 条提交的作者统一改写为真实身份（本地仓库无 remote 历史，安全）
  用法：pwsh -File .\scripts\git_set_author.ps1 -User <账号> [-Email <邮箱>]
#>
param(
  [Parameter(Mandatory = $true)][string]$User,
  [string]$Email,
  [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
  [switch]$NoRewriteHistory
)

$ErrorActionPreference = 'Stop'
$git = 'D:\Git\cmd\git.exe'
if (-not (Test-Path -LiteralPath $git)) { $git = (Get-Command git -ErrorAction Stop).Source }
if (-not $Email) { $Email = "$User@users.noreply.github.com" }
Set-Location -LiteralPath $RepoRoot

& $git config user.name  $User
& $git config user.email $Email
Write-Host "identity = $User <$Email>"

$remoteUrl = "https://github.com/$User/wifi-relay-smt-agent.git"
$existing = (& $git remote 2>&1 | Out-String)
if ($existing -match 'origin') { & $git remote set-url origin $remoteUrl } else { & $git remote add origin $remoteUrl }
Write-Host "remote origin = $remoteUrl"

$placeholder = '<' + '你的账号' + '>'
$urlAccount  = '(?<=github\.com/)[^/\s`]+(?=/wifi-relay-smt-agent)'
$changed = @()
Get-ChildItem -LiteralPath $RepoRoot -Recurse -File -Include *.md, *.json, *.ps1, *.js |
  Where-Object { $_.FullName -notlike '*\.git\*' } |
  ForEach-Object {
    $t = Get-Content -LiteralPath $_.FullName -Raw -Encoding utf8
    if (-not $t) { return }
    if ($t.Contains($placeholder) -or $t -match $urlAccount) {
      $new = $t -replace [regex]::Escape($placeholder), $User
      $new = $new -replace $urlAccount, $User
      Set-Content -LiteralPath $_.FullName -Value $new -Encoding utf8 -NoNewline
      $changed += $_.FullName
      Write-Host "替换: $($_.Name)"
    }
  }
if ($changed.Count -gt 0) {
  & $git add -A
  $msgFile = Join-Path $RepoRoot '.git\COMMIT_MSG_TMP'
  [System.IO.File]::WriteAllText($msgFile, 'docs: 替换仓库占位链接为真实 GitHub 账号', (New-Object System.Text.UTF8Encoding($false)))
  & $git commit -F $msgFile | Out-Null
  Remove-Item -LiteralPath $msgFile -Force -ErrorAction SilentlyContinue
  Write-Host '已提交占位符替换'
}

if (-not $NoRewriteHistory) {
  Write-Host '改写历史提交作者...'
  & $git rebase -r --root --exec 'git commit --amend --no-edit --reset-author' 2>&1 | Out-String | Write-Host
}

Write-Host ''
Write-Host '===== 作者核对 ====='
& $git log --format='%h  %an <%ae>  %s' | Out-String
Write-Host '===== 状态 ====='
& $git status --short --branch | Out-String
