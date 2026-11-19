<#
.SYNOPSIS
    Liga as configurações da máquina a este repositório e atualiza as listas exportadas.

.DESCRIPTION
    Arquivos são ligados por hardlink e pastas por junction. Nenhum dos dois exige
    administrador nem Developer Mode, mas os dois só funcionam no mesmo volume (C:).

    Alguns programas (Windows Terminal, Claude Code, o próprio git num checkout ou pull)
    salvam escrevendo um arquivo novo, o que quebra o hardlink. O sync detecta isso,
    mantém a versão mais recente e refaz o link. Rode depois de git pull e antes de commitar.

    Item que só existe na máquina é adotado: o arquivo vai para o repositório e o link
    volta para o lugar original. Quando a versão do repositório ganha de uma versão
    diferente na máquina, a da máquina fica salva ao lado com o sufixo .pre-dotfiles-<data>.

.PARAMETER SemExportar
    Não regrava packages\winget.json, packages\psmodules.json, env\user-path.txt e .env.

.PARAMETER Push
    Faz commit e push das mudanças depois do sync.

.PARAMETER Mensagem
    Mensagem do commit feito com -Push.

.EXAMPLE
    .\sync.ps1

.EXAMPLE
    .\sync.ps1 -Push -Mensagem 'Ajusta o tema do oh-my-posh'
#>
[CmdletBinding()]
param(
    [switch]$SemExportar,
    [switch]$Push,
    [string]$Mensagem = 'Atualiza configurações'
)

$ErrorActionPreference = 'Stop'
$Repo = $PSScriptRoot
$Documentos = [Environment]::GetFolderPath('MyDocuments')
$WindowsTerminal = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState'

# Repo: caminho dentro deste repositório. Alvo: onde o programa procura o arquivo ou a pasta.
# Opcional: só liga se a pasta do alvo já existir (programa instalado e aberto ao menos uma vez).
$Arquivos = @(
    @{ Repo = 'powershell\Microsoft.PowerShell_profile.ps1'; Alvo = Join-Path $Documentos 'PowerShell\Microsoft.PowerShell_profile.ps1' }
    @{ Repo = 'windows-terminal\settings.json'; Alvo = Join-Path $WindowsTerminal 'settings.json'; Opcional = $true }
    @{ Repo = 'git\.gitconfig'; Alvo = Join-Path $HOME '.gitconfig' }
    @{ Repo = 'claude\CLAUDE.md'; Alvo = Join-Path $HOME '.claude\CLAUDE.md' }
    @{ Repo = 'claude\RTK.md'; Alvo = Join-Path $HOME '.claude\RTK.md' }
    @{ Repo = 'claude\settings.json'; Alvo = Join-Path $HOME '.claude\settings.json' }
    @{ Repo = 'rtk\filters.toml'; Alvo = Join-Path $HOME '.rtk\filters.toml' }
    @{ Repo = 'agents\skill-lock.json'; Alvo = Join-Path $HOME '.agents\.skill-lock.json' }
)
$Pastas = @(
    @{ Repo = 'config\oh-my-posh'; Alvo = Join-Path $HOME '.config\oh-my-posh' }
    @{ Repo = 'config\fastfetch'; Alvo = Join-Path $HOME '.config\fastfetch' }
    @{ Repo = 'config\cava'; Alvo = Join-Path $HOME '.config\cava' }
)

function Get-Carimbo { Get-Date -Format 'yyyyMMdd-HHmmss' }

function Get-SemDrive([string]$Caminho) { ($Caminho -replace '^[A-Za-z]:', '').TrimEnd('\') }

function Write-Utf8([string]$Caminho, [string]$Texto) {
    [IO.File]::WriteAllText($Caminho, $Texto.TrimEnd() + "`n", (New-Object Text.UTF8Encoding $false))
}

# Verdadeiro quando $A e $B são dois nomes do mesmo arquivo (hardlink).
function Test-MesmoArquivo([string]$A, [string]$B) {
    $nomes = & fsutil hardlink list $A 2>$null
    if ($LASTEXITCODE -ne 0) { return $false }
    $procurado = Get-SemDrive $B
    return [bool]($nomes | Where-Object { (Get-SemDrive $_) -ieq $procurado })
}

function Sync-Arquivo([string]$NoRepo, [string]$Alvo) {
    $temRepo = Test-Path -LiteralPath $NoRepo
    $temAlvo = Test-Path -LiteralPath $Alvo
    if (-not $temRepo -and -not $temAlvo) { return 'ausente nos dois lados' }
    if ($temRepo -and $temAlvo -and (Test-MesmoArquivo $Alvo $NoRepo)) { return 'ok' }

    New-Item -ItemType Directory -Force -Path (Split-Path $NoRepo), (Split-Path $Alvo) | Out-Null
    if (-not $temRepo) {
        Copy-Item -LiteralPath $Alvo -Destination $NoRepo
        $estado = 'adotado'
    } elseif (-not $temAlvo) {
        $estado = 'criado'
    } elseif ((Get-FileHash -LiteralPath $Alvo).Hash -eq (Get-FileHash -LiteralPath $NoRepo).Hash) {
        $estado = 'religado (conteúdo igual)'
    } elseif ((Get-Item -LiteralPath $Alvo).LastWriteTimeUtc -gt (Get-Item -LiteralPath $NoRepo).LastWriteTimeUtc) {
        Copy-Item -LiteralPath $Alvo -Destination $NoRepo -Force
        $estado = 'religado (a versão da máquina era mais nova)'
    } else {
        $copia = "$Alvo.pre-dotfiles-$(Get-Carimbo)"
        Copy-Item -LiteralPath $Alvo -Destination $copia
        $estado = "religado (a versão do repositório era mais nova; a da máquina ficou em $copia)"
    }
    if ($temAlvo) { Remove-Item -LiteralPath $Alvo -Force }
    New-Item -ItemType HardLink -Path $Alvo -Value $NoRepo | Out-Null
    return $estado
}

function Sync-Pasta([string]$NoRepo, [string]$Alvo) {
    $item = Get-Item -LiteralPath $Alvo -Force -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'Junction' -and (@($item.Target)[0].TrimEnd('\') -ieq $NoRepo.TrimEnd('\'))) { return 'ok' }
    if ($item -and $item.LinkType) { throw "$Alvo já é um link ($($item.LinkType)) para outro lugar; resolva à mão." }

    $temRepo = Test-Path -LiteralPath $NoRepo
    if (-not $item -and -not $temRepo) { return 'ausente nos dois lados' }

    New-Item -ItemType Directory -Force -Path (Split-Path $Alvo) | Out-Null
    if ($item -and -not $temRepo) {
        New-Item -ItemType Directory -Force -Path (Split-Path $NoRepo) | Out-Null
        Move-Item -LiteralPath $Alvo -Destination $NoRepo
        $estado = 'adotado'
    } elseif ($item) {
        $copia = "$Alvo.pre-dotfiles-$(Get-Carimbo)"
        Move-Item -LiteralPath $Alvo -Destination $copia
        $estado = "criado (a pasta que existia na máquina ficou em $copia)"
    } else {
        $estado = 'criado'
    }
    New-Item -ItemType Junction -Path $Alvo -Value $NoRepo | Out-Null
    return $estado
}

function Write-Estado([string]$Nome, [string]$Estado) {
    $cor = if ($Estado -eq 'ok') { 'Green' } elseif ($Estado -like 'ERRO*') { 'Red' } else { 'Yellow' }
    Write-Host ('  {0,-46} {1}' -f $Nome, $Estado) -ForegroundColor $cor
}

function Export-Lista {
    $pacotes = Join-Path $Repo 'packages'
    New-Item -ItemType Directory -Force -Path $pacotes, (Join-Path $Repo 'env') | Out-Null

    # Programas do winget. A data de criação sai do arquivo para não gerar diff a cada sync.
    $winget = Join-Path $pacotes 'winget.json'
    & winget export -o $winget --accept-source-agreements --disable-interactivity | Out-Null
    if (Test-Path -LiteralPath $winget) {
        $json = Get-Content -LiteralPath $winget -Raw | ConvertFrom-Json
        $json.PSObject.Properties.Remove('CreationDate')
        Write-Utf8 $winget ($json | ConvertTo-Json -Depth 10)
    } else {
        Write-Warning 'winget export não gerou o arquivo; packages\winget.json não foi atualizado.'
    }

    $modulos = @(Get-InstalledModule -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object {
            [ordered]@{ Name = $_.Name; Version = "$($_.Version)"; Repository = $_.Repository }
        })
    Write-Utf8 (Join-Path $pacotes 'psmodules.json') (ConvertTo-Json -InputObject $modulos -Depth 3)

    $path = [Environment]::GetEnvironmentVariable('Path', 'User') -split ';' | Where-Object { $_ }
    Write-Utf8 (Join-Path $Repo 'env\user-path.txt') ($path -join "`n")

    # Segredos: o .env fica fora do git e recebe os valores atuais das variáveis listadas no .env.example.
    $nomes = Get-Content -LiteralPath (Join-Path $Repo '.env.example') | ForEach-Object {
        if ($_ -match '^\s*([A-Za-z_]\w*)=') { $Matches[1] }
    }
    $linhas = foreach ($nome in $nomes) {
        $valor = [Environment]::GetEnvironmentVariable($nome, 'User')
        if (-not $valor) { Write-Warning "$nome não está nas variáveis de usuário; ficou vazia no .env." }
        "$nome=$valor"
    }
    Write-Utf8 (Join-Path $Repo '.env') ($linhas -join "`n")
}

$problemas = 0
Write-Host 'Arquivos (hardlink)' -ForegroundColor Cyan
foreach ($i in $Arquivos) {
    if ($i.Opcional -and -not (Test-Path -LiteralPath (Split-Path $i.Alvo))) {
        Write-Estado $i.Repo "pulado: $(Split-Path $i.Alvo) não existe (abra o programa uma vez e rode de novo)"
        continue
    }
    try { $estado = Sync-Arquivo (Join-Path $Repo $i.Repo) $i.Alvo } catch { $estado = "ERRO: $($_.Exception.Message)"; $problemas++ }
    Write-Estado $i.Repo $estado
}
Write-Host 'Pastas (junction)' -ForegroundColor Cyan
foreach ($i in $Pastas) {
    try { $estado = Sync-Pasta (Join-Path $Repo $i.Repo) $i.Alvo } catch { $estado = "ERRO: $($_.Exception.Message)"; $problemas++ }
    Write-Estado $i.Repo $estado
}

if (-not $SemExportar) {
    Write-Host 'Listas (winget, módulos, PATH, .env)' -ForegroundColor Cyan
    Export-Lista
    Write-Host '  exportadas'
}

if ($Push) {
    & git -C $Repo add -A
    if (& git -C $Repo status --porcelain) {
        & git -C $Repo commit -m $Mensagem
        if ($LASTEXITCODE -ne 0) { throw 'O commit falhou (o hook pre-commit pode ter bloqueado um segredo).' }
        & git -C $Repo push
    } else {
        Write-Host 'Nada para commitar.'
    }
} elseif (Test-Path -LiteralPath (Join-Path $Repo '.git')) {
    $mudancas = & git -C $Repo status --porcelain
    if ($mudancas) {
        Write-Host 'Mudanças ainda não commitadas:' -ForegroundColor Cyan
        $mudancas | ForEach-Object { Write-Host "  $_" }
    }
}

if ($problemas) { exit 1 }
