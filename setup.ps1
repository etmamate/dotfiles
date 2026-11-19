<#
.SYNOPSIS
    Prepara uma máquina nova a partir deste repositório.

.DESCRIPTION
    Roda sem administrador, no Windows PowerShell 5.1 ou no PowerShell 7.
      1. Instala os programas de packages\winget.json.
      2. Instala os módulos do PowerShell de packages\psmodules.json.
      3. Instala a Nerd Font usada pelo Windows Terminal e pelo oh-my-posh.
      4. Grava como variáveis de ambiente de usuário as linhas preenchidas do .env.
      5. Acrescenta ao PATH do usuário as entradas de env\user-path.txt que existem no disco.
      6. Ativa o hook que bloqueia commit de segredo e roda o sync.ps1 para criar os links.

    Copie o .env da máquina antiga para a raiz do repositório antes de rodar. Ele não vai
    para o git. Sem ele, o passo 4 é pulado e o setup avisa.

.PARAMETER SemPacotes
    Pula os passos 1 a 3.

.PARAMETER SemWinget
    Pula só o passo 1. Usado quando o script se reabre no PowerShell 7 depois do winget.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\setup.ps1
#>
[CmdletBinding()]
param(
    [switch]$SemPacotes,
    [switch]$SemWinget
)

$ErrorActionPreference = 'Stop'
$Repo = $PSScriptRoot
$Fonte = 'AdwaitaMono'

function Update-PathDaSessao {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

if (-not $SemPacotes -and -not $SemWinget) {
    Write-Host '== Programas (winget)' -ForegroundColor Cyan
    & winget import -i (Join-Path $Repo 'packages\winget.json') --accept-package-agreements --accept-source-agreements --ignore-unavailable
    Update-PathDaSessao

    # Módulos instalados pelo 5.1 vão para outra pasta e o PowerShell 7 não os enxerga.
    # Se o 7 acabou de ser instalado, o resto do setup continua nele.
    if ($PSVersionTable.PSVersion.Major -lt 7 -and (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        & pwsh -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -SemWinget
        exit $LASTEXITCODE
    }
}

if (-not $SemPacotes) {
    Write-Host '== Módulos do PowerShell' -ForegroundColor Cyan
    $modulos = Get-Content -LiteralPath (Join-Path $Repo 'packages\psmodules.json') -Raw | ConvertFrom-Json
    foreach ($m in @($modulos)) {
        if (Get-Module -ListAvailable -Name $m.Name) { Write-Host "  $($m.Name) já instalado"; continue }
        Install-Module -Name $m.Name -Repository $m.Repository -Scope CurrentUser -Force
        Write-Host "  $($m.Name) instalado"
    }

    Write-Host "== Fonte $Fonte Nerd Font" -ForegroundColor Cyan
    if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
        & oh-my-posh font install $Fonte
    } else {
        Write-Warning "oh-my-posh não está no PATH. Instale a fonte depois com: oh-my-posh font install $Fonte"
    }
}

Write-Host '== Variáveis de ambiente (.env)' -ForegroundColor Cyan
$arquivoEnv = Join-Path $Repo '.env'
if (Test-Path -LiteralPath $arquivoEnv) {
    foreach ($linha in Get-Content -LiteralPath $arquivoEnv) {
        if ($linha -match '^\s*([A-Za-z_]\w*)=(.+)$') {
            [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'User')
            Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2]
            Write-Host "  $($Matches[1]) gravada"
        }
    }
} else {
    Write-Warning '.env não encontrado. Copie o da máquina antiga (ou preencha a partir do .env.example) e rode de novo com -SemPacotes.'
}

Write-Host '== PATH do usuário' -ForegroundColor Cyan
$atual = @([Environment]::GetEnvironmentVariable('Path', 'User') -split ';' | Where-Object { $_ })
$novas = @(Get-Content -LiteralPath (Join-Path $Repo 'env\user-path.txt') | Where-Object {
        $_ -and ($atual -notcontains $_) -and (Test-Path -LiteralPath $_)
    })
if ($novas) {
    [Environment]::SetEnvironmentVariable('Path', (($atual + $novas) -join ';'), 'User')
    $novas | ForEach-Object { Write-Host "  + $_" }
} else {
    Write-Host '  nada a acrescentar'
}
Update-PathDaSessao

Write-Host '== Links' -ForegroundColor Cyan
& git -C $Repo config core.hooksPath .githooks
& (Join-Path $Repo 'sync.ps1') -SemExportar

Write-Host ''
Write-Host 'Pronto. Feche e abra o terminal para carregar PATH, variáveis e profile.' -ForegroundColor Green
Write-Host 'Ainda à mão (ver README): Claude Code, skills do npx e credencial do Harlequin.'
