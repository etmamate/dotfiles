# dotfiles

Configuração do terminal no Windows: PowerShell, oh-my-posh, Windows Terminal, git, Claude Code, RTK, fastfetch e cava. Inclui também a lista de programas e de módulos e as variáveis de ambiente.

## Como funciona

Os arquivos de configuração moram aqui. Cada programa continua lendo do lugar de sempre porque o `sync.ps1` liga o lugar original ao repositório:

- **arquivo**: hardlink (os dois caminhos são o mesmo arquivo);
- **pasta**: junction (a pasta original aponta para a pasta do repositório).

Nenhum dos dois exige administrador nem Developer Mode. Symlink exigiria, e nesta máquina não há nenhum dos dois.

| No repositório | Na máquina |
|---|---|
| `powershell/Microsoft.PowerShell_profile.ps1` | `Documents\PowerShell\Microsoft.PowerShell_profile.ps1` |
| `windows-terminal/settings.json` | `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json` |
| `git/.gitconfig` | `~\.gitconfig` |
| `claude/CLAUDE.md`, `RTK.md`, `settings.json` | `~\.claude\` |
| `rtk/filters.toml` | `~\.rtk\filters.toml` |
| `agents/skill-lock.json` | `~\.agents\.skill-lock.json` |
| `config/oh-my-posh/` | `~\.config\oh-my-posh\` (junction) |
| `config/fastfetch/` | `~\.config\fastfetch\` (junction) |
| `config/cava/` | `~\.config\cava\` (junction) |

Arquivos gerados pelo `sync.ps1`:

- `packages/winget.json`: programas instalados (`winget export`);
- `packages/psmodules.json`: módulos do PowerShell;
- `env/user-path.txt`: PATH do usuário;
- `.env`: valores das variáveis secretas. Fica fora do git.

### Limite do hardlink

Programa que salva escrevendo um arquivo novo quebra o hardlink: o Windows Terminal e o Claude Code fazem isso, e o git também, num `pull` ou `checkout`. Nesse caso o arquivo do repositório e o da máquina passam a ser dois. O `sync.ps1` detecta, fica com a versão mais recente e refaz o link. Quando a versão do repositório ganha, a da máquina fica salva ao lado com o sufixo `.pre-dotfiles-<data>`.

Por isso: rode o `sync.ps1` antes de commitar e depois de todo `git pull`.

## Uso no dia a dia

```powershell
cd ~\dotfiles
.\sync.ps1                                   # religa o que quebrou e atualiza as listas
.\sync.ps1 -Push -Mensagem 'Ajusta o tema'   # idem, mais commit e push
git pull; .\sync.ps1 -SemExportar            # puxa de outra máquina e religa
```

Para versionar um arquivo novo, acrescente a linha em `$Arquivos` ou `$Pastas` no topo do `sync.ps1` e rode o script. O que existe só na máquina é adotado.

## Segredos

Nenhum segredo vai para o git.

- A chave do OpenWeatherMap saiu do tema: o segmento `owm` usa `{{ .Env.OWM_API_KEY }}` e a função `clima` lê `$env:OWM_API_KEY`.
- Os nomes das variáveis secretas ficam no `.env.example`. Os valores ficam no `.env`, que o `sync.ps1` regrava a partir das variáveis de usuário.
- O hook `.githooks/pre-commit` bloqueia o commit quando algum valor do `.env` aparece nas mudanças. O `setup.ps1` liga o hook; num clone feito à mão, rode `git config core.hooksPath .githooks`.

Para levar o `.env` a outra máquina, use um meio seguro (gerenciador de senhas, pendrive). Não use e-mail nem chat.

## Migrar para outra máquina

### 1. Na máquina antiga

Atualize o repositório para o GitHub ter a versão mais recente de tudo (links, lista do winget, módulos e PATH):

```powershell
cd ~\dotfiles
.\sync.ps1 -Push -Mensagem 'Antes de trocar de máquina'
```

Leve o `~\dotfiles\.env` por um meio seguro: gerenciador de senhas (Bitwarden, 1Password, nota segura) ou pendrive. Ele tem as chaves e não está no GitHub. Não mande por e-mail nem por chat.

### 2. Na máquina nova

Use o Windows PowerShell comum, sem administrador.

1. Instale o Git e o GitHub CLI:

   ```powershell
   winget install Git.Git GitHub.cli
   ```

   Feche e abra o terminal para carregar o PATH.

2. Faça login no GitHub e clone. O repositório é privado, então o clone exige login. Ele precisa ficar em `~\dotfiles`, no mesmo volume (C:) das configurações, porque hardlink não atravessa volumes.

   ```powershell
   gh auth login
   gh repo clone etmamate/dotfiles $HOME\dotfiles
   ```

3. Copie o `.env` da máquina antiga para `~\dotfiles\.env`.

4. Abra o Windows Terminal uma vez e feche. Ele cria a pasta de configuração na primeira abertura; sem ela, o sync pula o `settings.json`.

5. Rode o setup:

   ```powershell
   powershell -ExecutionPolicy Bypass -File $HOME\dotfiles\setup.ps1
   ```

   O `setup.ps1`:
   - instala os programas do `packages\winget.json`;
   - continua no PowerShell 7 quando o 7 é instalado nesse passo (módulos instalados pelo 5.1 ficam numa pasta que o 7 não lê);
   - instala os módulos do `packages\psmodules.json` e a fonte AdwaitaMono Nerd Font;
   - grava como variáveis de usuário as linhas preenchidas do `.env`;
   - acrescenta ao PATH do usuário as entradas do `env\user-path.txt` que existem no disco;
   - liga o hook anti-segredo e cria os links.

   A instalação dos programas demora (Visual Studio, SQL Server). Se um pacote falhar, os outros seguem. Para repetir sem reinstalar programas: `.\setup.ps1 -SemPacotes`.

6. Feche e abra o terminal. O prompt deve aparecer com o tema, os ícones e a temperatura.

Se o usuário do Windows tiver outro nome na máquina nova, as entradas do PATH com o caminho antigo são puladas. O resto da configuração usa `$HOME` e não depende do nome.

### 3. O que fica de fora e precisa ser feito à mão

- **Claude Code (CLI)**: não vem do winget. Instale com `irm https://claude.ai/install.ps1 | iex`. Depois rode `claude` para fazer login. Os plugins voltam pelo `enabledPlugins` do `claude/settings.json`. Histórico e memórias não são versionados.
- **uv**: também não vem do winget. Instale com `winget install astral-sh.uv` ou com o instalador oficial.
- **Skills do `npx skills`**: o `agents/skill-lock.json` registra a origem. Reinstale com `npx skills add mattpocock/skills` e `npx skills add vercel-labs/skills`.
- **Harlequin (`hq`)**: a credencial `~\.config\harlequin\mateus.dev.xml` é cifrada com DPAPI e só abre no usuário e na máquina que a criaram. Recrie com `Get-Credential mateus.dev | Export-Clixml "$HOME\.config\harlequin\mateus.dev.xml"`. O cache `ew-bases.json` lista as bases dos clientes e também ficou fora do repositório; recrie com `hq -Atualizar`.
- **Catálogos do `hq`**: `Documents\escolaweb-db\publish\escolas.json` e `~\publish\conexoes.json` vêm dos repositórios dos MCPs, não daqui. Clone esses repositórios antes de usar o `hq`.

## Usar mais de uma máquina

Na máquina onde a configuração mudou:

```powershell
cd ~\dotfiles
.\sync.ps1 -Push -Mensagem 'O que mudou'
```

Na outra:

```powershell
cd ~\dotfiles
git pull; .\sync.ps1 -SemExportar
```

O `git pull` quebra o hardlink dos arquivos que ele atualiza. Sem o sync logo depois, a máquina continua usando a versão antiga. O `-SemExportar` evita regravar a lista do winget e o PATH desta máquina por cima dos da outra.
