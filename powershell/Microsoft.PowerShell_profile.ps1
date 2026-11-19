oh-my-posh init pwsh --config "$HOME\.config\oh-my-posh\tema.omp.json" | Invoke-Expression
# Terminal-Icons sob demanda: o módulo (~0,9 s) só carrega no primeiro ls/dir/gci da sessão.
# Para voltar ao carregamento na abertura, troque para $false.
$TerminalIconsSobDemanda = $true
if ($TerminalIconsSobDemanda) {
    function global:Get-ChildItem {
        Remove-Item Function:\Get-ChildItem
        Import-Module -Name Terminal-Icons -Global
        Microsoft.PowerShell.Management\Get-ChildItem @args
    }
} else {
    Import-Module -Name Terminal-Icons
}

# Clima sob demanda (OpenWeatherMap). Uso: clima | clima "Sao Paulo,BR" | clima -Horas 12
function clima {
    param(
        [string]$Cidade = 'Vitoria,BR',
        [ValidateRange(3, 120)][int]$Horas = 24
    )
    # A chave fica na variável de ambiente de usuário OWM_API_KEY (o tema do oh-my-posh lê a mesma).
    $key = $env:OWM_API_KEY
    if (-not $key) { Write-Warning 'Variável de ambiente OWM_API_KEY não definida (ver ~\dotfiles\.env.example).'; return }

    $base = 'https://api.openweathermap.org/data/2.5'
    $qs   = "q=$([uri]::EscapeDataString($Cidade))&units=metric&lang=pt_br&appid=$key"
    try {
        $agora = Invoke-RestMethod "$base/weather?$qs" -TimeoutSec 10
        $prev  = Invoke-RestMethod "$base/forecast?$qs&cnt=$([math]::Ceiling($Horas / 3))" -TimeoutSec 10
    } catch {
        $code = $_.Exception.Response.StatusCode.value__
        switch ($code) {
            401     { Write-Warning 'API key inválida ou ainda não ativada (401).' }
            404     { Write-Warning "Cidade '$Cidade' não encontrada (404). Tente o formato 'Cidade,BR'." }
            default { Write-Warning "Falha ao consultar o OpenWeatherMap: $($_.Exception.Message)" }
        }
        return
    }

    $tz = $agora.timezone
    Write-Host ''
    Write-Host "  $($agora.name), $($agora.sys.country)" -ForegroundColor Cyan
    Write-Host ("  {0:N0}°C (sensação {1:N0}°C)  {2}" -f $agora.main.temp, $agora.main.feels_like, $agora.weather[0].description)
    Write-Host ("  Umidade {0}%   Vento {1:N0} km/h   Mín {2:N0}°C / Máx {3:N0}°C" -f $agora.main.humidity, ($agora.wind.speed * 3.6), $agora.main.temp_min, $agora.main.temp_max)
    Write-Host ''
    Write-Host "  Próximas $Horas h" -ForegroundColor Cyan
    $prev.list | ForEach-Object {
        $hora  = [DateTimeOffset]::FromUnixTimeSeconds($_.dt + $tz).UtcDateTime
        $chuva = [math]::Round($_.pop * 100)
        Write-Host ("  {0:ddd HH:mm}  {1,4:N0}°C  {2,3}% chuva  {3}" -f $hora, $_.main.temp, $chuva, $_.weather[0].description)
    }
    Write-Host ''
}

# Harlequin nas bases MySQL do EscolaWeb (EW10 = *.wakke.co, EW11 = bd11).
# Uso: hq anjo | hq anjo -Ew 11 | hq "ancora*" -Lista | hq -Atualizar
# As bases vêm dos JSONs dos MCPs escolaweb-db e migracoes-mcp (lidos só no primeiro uso)
# e do cache gerado por 'hq -Atualizar' (SHOW DATABASES em cada host, cobre o que falta nos JSONs).
# Usuário e senha vêm de um PSCredential salvo com DPAPI (só o seu usuário do Windows decifra).
# Para criar/trocar: Get-Credential mateus.dev | Export-Clixml "$HOME\.config\harlequin\mateus.dev.xml"
$EwHarlequin = @{
    Catalogos = @(
        "$HOME\Documents\escolaweb-db\publish\escolas.json"
        "$HOME\publish\conexoes.json"
    )
    Cache     = "$HOME\.config\harlequin\ew-bases.json"
    Projetos  = [ordered]@{
        '10' = @{ Host = '*.wakke.co';                   Credencial = "$HOME\.config\harlequin\mateus.dev.xml" }
        '11' = @{ Host = 'bd11.sistemaescolaweb.com.br'; Credencial = "$HOME\.config\harlequin\mateus.dev.xml" }
    }
}

function Get-EwBase {
    param([string]$Base = '*', [string]$Ew, [switch]$Recarregar)
    if ($Recarregar -or -not $script:EwBasesCache) {
        $vistos = @{}
        $script:EwBasesCache = foreach ($arq in @($EwHarlequin.Catalogos) + $EwHarlequin.Cache) {
            if (-not (Test-Path $arq)) { if ($arq -ne $EwHarlequin.Cache) { Write-Warning "Catálogo não encontrado: $arq" }; continue }
            $json = Get-Content $arq -Raw | ConvertFrom-Json
            foreach ($c in @($json.escolas) + @($json.conexoes)) {
                if (-not $c -or ($c.tipo -and $c.tipo -ne 'mysql')) { continue }
                $proj = $EwHarlequin.Projetos.Keys | Where-Object { $c.host -like $EwHarlequin.Projetos[$_].Host } | Select-Object -First 1
                $chave = "$proj|$($c.host)|$($c.database)"
                if (-not $proj -or $vistos[$chave]) { continue }
                $vistos[$chave] = $true
                [pscustomobject]@{ Ew = $proj; Host = $c.host; Base = $c.database; Porta = if ($c.porta) { $c.porta } else { 3306 } }
            }
        }
        $script:EwBasesCache = $script:EwBasesCache | Sort-Object Base, Ew, Host
    }
    $script:EwBasesCache | Where-Object { $_.Base -like $Base -and (-not $Ew -or $_.Ew -eq $Ew) }
}

function Get-EwCredencial {
    param([string]$Ew)
    $arq = $EwHarlequin.Projetos[$Ew].Credencial
    if (Test-Path $arq) { return Import-Clixml $arq }
    Write-Warning "Credencial não encontrada. Crie com: Get-Credential | Export-Clixml '$arq'"
}

# Lê SHOW DATABASES de cada host conhecido e grava no cache (mesmo formato do conexoes.json).
function Update-EwBase {
    $sistema = 'information_schema', 'mysql', 'performance_schema', 'sys'
    $hosts   = Get-EwBase -Recarregar | Group-Object Ew, Host | ForEach-Object { $_.Group[0] }
    $pwdAnterior = $env:MYSQL_PWD
    try {
        $conexoes = foreach ($h in $hosts) {
            $cred = Get-EwCredencial $h.Ew
            if (-not $cred) { continue }
            $usuario = $cred.UserName
            $env:MYSQL_PWD = $cred.GetNetworkCredential().Password
            $dbs = & mysql -h $h.Host -P $h.Porta -u $usuario -N -B --connect-timeout=8 -e 'SHOW DATABASES' 2>$null
            if ($LASTEXITCODE) { Write-Warning "Falha ao listar $($h.Host) como $usuario"; continue }
            $dbs = @($dbs | Where-Object { $_ -notin $sistema })
            Write-Host ("  EW{0}  {1,-30} {2,4} bases" -f $h.Ew, $h.Host, $dbs.Count)
            foreach ($db in $dbs) { [ordered]@{ tipo = 'mysql'; host = $h.Host; porta = $h.Porta; database = $db } }
        }
    } finally { $env:MYSQL_PWD = $pwdAnterior }
    if (-not $conexoes) { Write-Warning 'Nenhum host respondeu; cache anterior mantido.'; return }
    New-Item -ItemType Directory -Force (Split-Path $EwHarlequin.Cache) | Out-Null
    @{ conexoes = @($conexoes) } | ConvertTo-Json -Depth 3 | Set-Content $EwHarlequin.Cache -Encoding utf8
    $null = Get-EwBase -Recarregar
}

function hq {
    param(
        [Parameter(Position = 0)][string]$Base,
        [ValidateSet('10', '11')][string]$Ew,
        [switch]$Lista,
        [switch]$Recarregar,
        [switch]$Atualizar
    )
    if ($Atualizar) { Update-EwBase; if (-not $Base) { return } }
    if (-not $Base) { Write-Host '  Uso: hq <base> [-Ew 10|11] [-Lista] [-Recarregar] [-Atualizar]   (aceita curinga: hq "ang*")'; return }

    $alvos = @(Get-EwBase $Base -Ew $Ew -Recarregar:$Recarregar)
    if (-not $alvos -and $Base -notmatch '[*?]') { $alvos = @(Get-EwBase "*$Base*" -Ew $Ew) }
    if ($Lista) { return $alvos }

    switch ($alvos.Count) {
        0 { Write-Warning "Base '$Base' não encontrada$(if ($Ew) { " no EW$Ew" }). Se o JSON mudou, rode com -Recarregar."; return }
        1 { $alvo = $alvos[0] }
        default {
            Write-Host ''
            for ($i = 0; $i -lt $alvos.Count; $i++) {
                Write-Host ("  [{0}] EW{1}  {2,-30} {3}" -f ($i + 1), $alvos[$i].Ew, $alvos[$i].Host, $alvos[$i].Base)
            }
            $n = Read-Host "  Qual conexão? (1-$($alvos.Count), Enter cancela)"
            if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $alvos.Count) { return }
            $alvo = $alvos[[int]$n - 1]
        }
    }

    $cred = Get-EwCredencial $alvo.Ew
    if (-not $cred) { return }

    Write-Host "  Abrindo EW$($alvo.Ew)  $($alvo.Host)/$($alvo.Base)  como $($cred.UserName)" -ForegroundColor Cyan
    harlequin -a mysql --host $alvo.Host --port $alvo.Porta --database $alvo.Base --user $cred.UserName --password $cred.GetNetworkCredential().Password
}

Register-ArgumentCompleter -CommandName hq -ParameterName Base -ScriptBlock {
    param($comando, $parametro, $palavra, $ast, $outros)
    Get-EwBase "$palavra*" -Ew $outros['Ew'] | Select-Object -ExpandProperty Base -Unique |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_) }
}

# Leitor de EPUB/MOBI/AZW3 no terminal. Lista os livros da pasta Livro (com subpastas) e abre o escolhido.
# Uso: livros | livros marx | livros 2 | livros marx --buscar "trecho" | livros marx --sumario
$LeitorEpub = @{
    Script = "$HOME\Documents\leitor-epub\leitor_epub.py"
    Pasta  = "$HOME\Documents\leitor-epub\Livro"
    Tipos  = '.epub', '.mobi', '.azw3', '.azw'
}

function livros {
    param(
        [Parameter(Position = 0)][string]$Filtro,
        [Parameter(ValueFromRemainingArguments)][string[]]$Extras
    )
    $todos = @(Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $LeitorEpub.Pasta -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in $LeitorEpub.Tipos } | Sort-Object Name)
    if (-not $todos) { Write-Warning "Nenhum epub/mobi/azw3 em $($LeitorEpub.Pasta)"; return }

    # 'livros 3' abre o 3º da lista completa; 'livros marx' filtra pelo nome.
    if ($Filtro -match '^\d+$' -and [int]$Filtro -ge 1 -and [int]$Filtro -le $todos.Count) {
        $lista = @($todos[[int]$Filtro - 1])
    } elseif ($Filtro) {
        $lista = @($todos | Where-Object { $_.Name -like "*$Filtro*" })
        if (-not $lista) { Write-Warning "Nenhum livro com '$Filtro' no nome."; return }
    } else {
        $lista = $todos
    }

    if ($lista.Count -eq 1) {
        $livro = $lista[0]
    } else {
        Write-Host ''
        for ($i = 0; $i -lt $lista.Count; $i++) {
            $rel = $lista[$i].FullName.Substring($LeitorEpub.Pasta.Length + 1)
            Write-Host ("  [{0,2}] {1,-5} {2}" -f ($i + 1), $lista[$i].Extension.TrimStart('.').ToUpper(), $rel)
        }
        $n = Read-Host "  Qual livro? (1-$($lista.Count), Enter cancela)"
        if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $lista.Count) { return }
        $livro = $lista[[int]$n - 1]
    }

    Write-Host "  Abrindo $($livro.Name)" -ForegroundColor Cyan
    $opcoes = @($Extras | Where-Object { $_ })
    uv run $LeitorEpub.Script $livro.FullName @opcoes
}

Register-ArgumentCompleter -CommandName livros -ParameterName Filtro -ScriptBlock {
    param($comando, $parametro, $palavra, $ast, $outros)
    Microsoft.PowerShell.Management\Get-ChildItem -LiteralPath $LeitorEpub.Pasta -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in $LeitorEpub.Tipos -and $_.Name -like "*$palavra*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new("'$($_.BaseName)'", $_.Name, 'ParameterValue', $_.FullName) }
}

fastfetch
