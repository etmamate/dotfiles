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

## Máquina nova

1. Instale o Git: `winget install Git.Git`.
2. Clone: `git clone https://github.com/<usuário>/dotfiles $HOME\dotfiles`.
3. Copie o `.env` da máquina antiga para `~\dotfiles\.env`.
4. Abra o Windows Terminal uma vez, para ele criar a pasta de configuração.
5. Rode `powershell -ExecutionPolicy Bypass -File $HOME\dotfiles\setup.ps1`.
6. Feche e abra o terminal.

O `setup.ps1` instala os programas do winget, os módulos, a fonte AdwaitaMono Nerd Font, grava as variáveis e o PATH e cria os links. Se começar no Windows PowerShell 5.1 e o PowerShell 7 for instalado pelo winget, o resto continua no 7.

### O que fica de fora e precisa ser feito à mão

- **Claude Code (CLI)**: não vem do winget. Instale com `irm https://claude.ai/install.ps1 | iex`. Os plugins voltam pelo `enabledPlugins` do `claude/settings.json`. Login, histórico e memórias não são versionados.
- **uv**: também não vem do winget. Instale com `winget install astral-sh.uv` ou com o instalador oficial.
- **Skills do `npx skills`**: o `agents/skill-lock.json` registra a origem. Reinstale com `npx skills add mattpocock/skills` e `npx skills add vercel-labs/skills`.
- **Harlequin (`hq`)**: a credencial `~\.config\harlequin\mateus.dev.xml` é cifrada com DPAPI e só abre no usuário e na máquina que a criaram. Recrie com `Get-Credential mateus.dev | Export-Clixml "$HOME\.config\harlequin\mateus.dev.xml"`. O cache `ew-bases.json` lista as bases dos clientes e também ficou fora do repositório; recrie com `hq -Atualizar`.
- **Catálogos do `hq`**: `Documents\escolaweb-db\publish\escolas.json` e `~\publish\conexoes.json` vêm dos repositórios dos MCPs, não daqui.
