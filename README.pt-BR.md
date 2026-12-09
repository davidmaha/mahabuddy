# MahaBuddy

Um companheiro nativo para macOS do [Claude Code](https://claude.com/claude-code): um robô em pixel art que fica flutuando, mostra o que o Claude está fazendo e deixa você conversar, aprovar permissões e navegar por arquivos — **sem abrir a janela do Claude**.

> 🇬🇧 English: [README.md](README.md)

<p align="center">
  <img src="docs/media/robot-idle.gif" width="110" alt="Descansando">
  <img src="docs/media/robot-working.gif" width="110" alt="Trabalhando">
  <img src="docs/media/robot-attention.gif" width="110" alt="Precisa de você">
  <img src="docs/media/robot-done.gif" width="110" alt="Pronto">
  <img src="docs/media/robot-error.gif" width="110" alt="Erro">
</p>
<p align="center"><sub>Descansando · Trabalhando · Precisa de você · Pronto · Erro</sub></p>

## Telas

<table>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/pt/chat.png" width="400" alt="Chat com Markdown e blocos de código"><br><sub>Chat com Markdown e blocos de código</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/pt/approve.png" width="400" alt="Aprove ou negue sem abrir a janela do Claude"><br><sub>Aprove ou negue sem abrir a janela do Claude</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/pt/chats.png" width="400" alt="Seus chats, organizados em seções"><br><sub>Seus chats, organizados em seções</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/pt/pets.png" width="400" alt="Pets: níveis, cores e acessórios"><br><sub>Pets: níveis, cores e acessórios</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/pt/music.png" width="400" alt="Música e timer de foco"><br><sub>Música e timer de foco</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/pt/notes.png" width="400" alt="Notas, prompts salvos e área de transferência"><br><sub>Notas, prompts salvos e área de transferência</sub></td>
</tr>
<tr>
<td valign="top" align="center"><img src="docs/media/screens/pt/dev.png" width="400" alt="Status e commits do git"><br><sub>Status e commits do git</sub></td>
<td valign="top" align="center"><img src="docs/media/screens/pt/accessories.png" width="400" alt="Acessórios e cores, liberados por nível"><br><sub>Acessórios e cores, liberados por nível</sub></td>
</tr>
</table>

<sub>Todas as telas usam dados de demonstração inventados.</sub>

## Recursos

- **Sempre à mão** — robô flutuante (ou ícone na barra de menus) que reflete o estado: trabalhando, precisa de você, pronto.
- **Sessões simultâneas** — um balão por chat ativo, com o título e a ação atual.
- **Chat pelo robô** — chats recentes (inclusive os iniciados no VS Code ou no terminal), Markdown completo (negrito, código, blocos com *Copiar*, listas, tabelas), progresso ao vivo (chamadas de ferramentas e raciocínio aparecem no chat, inclusive de chats rodando no app do Claude), anexos (arquivos, fotos, pastas — ou cole com `⌘V`: prints e arquivos copiados anexam sozinhos), menus separados de Comandos e Skills, modelo e esforço, anel de contexto (clique para /compact), busca dentro do chat (`⌘F`) e seta para ir ao fim.
- **Aprovação por fora** — pedidos de permissão aparecem no robô com *Aprovar / Negar*. Com o robô fechado ou sem resposta, o Claude volta ao aviso normal. **Leia [Permissões e aprovação automática](#permissões-e-aprovação-automática) antes de usar.**
- **Limites do plano** — barras de 5 horas e semanal (atualizam a cada resposta e assim que uma janela reinicia). O anel do campo de mensagem é a *janela de contexto*, outra coisa.
- **Redimensionável e recolhe sozinho** — arraste o canto para mudar o tamanho (Chats e Arquivos usam o mesmo); o cartão recolhe ao clicar em outro app (dá para desligar).
- **Explorer estilo Finder** — barra lateral (Favoritos, Downloads, Lixeira, iCloud, discos), caminho clicável, *ir para pasta*, abrir / renomear / copiar / recortar / colar / duplicar / criar / Lixeira com desfazer, arrastar e soltar, prévias de Markdown, HTML, CSV, imagens e código com realce.
- **Tema próprio** — claro, escuro ou do sistema. Interface em **português** e **inglês**.
- **Atalhos globais** — `⌃⌥B` mostra/oculta o robô, `⌃⌥E` abre o explorer, `⌃⌥Espaço` pergunta rápida (digite, Enter e um chat novo começa).
- **Pergunta rápida e seleção** — `⌃⌥Espaço` (configurável em *Atalhos…*) abre um campo estilo Spotlight; `⌃⌥A` (ou *Serviços ▸ Perguntar ao Claude (MahaBuddy)* em qualquer app) manda o texto selecionado como contexto. O `⌃⌥A` precisa da permissão de Acessibilidade (ele copia a seleção por você e restaura sua área de transferência).
- **Dia a dia do chat** — arraste arquivos para o chat, interrompa uma resposta, organize chats em seções (Fixados, Geral e as suas), renomeie e oculte (clique direito) e receba notificações do macOS quando um chat termina ou precisa de aprovação com o cartão recolhido.
- **Pets** — escolha um personagem na engrenagem (ou *Nenhum*, só com a barra mini) e crie o seu com um JSON simples: veja [docs/PETS.md](docs/PETS.md).
- **Música & foco** — capa do álbum, progresso, playlists salvas e letra sincronizada opcional no **Spotify**, estilos prontos (também no **YouTube Music**), timer Pomodoro que premia o pet e um modo opcional "tocar enquanto o Claude trabalha". Veja [docs/MUSIC.md](docs/MUSIC.md).
- **Aba Pets** — galeria, tamanho, cor, acessórios, importação por arrastar (`.json`/`.mahapet` do MahaBuddy e o formato Codex de [codex-pets.net](https://codex-pets.net)) e *Criar pet* (pede ao Claude para desenhar um). As ações de cuidado são animadas (alimentar, dormir, acariciar).
- **Moedas e níveis** — você ganha moedas e XP com o uso real do Claude e cuidando do pet; as ações de cuidado gastam cargas que voltam a cada 20 minutos. Os níveis liberam pets e acessórios; as moedas compram comida e cores extras.
- **Lado Tamagotchi** — o pet tem saciedade (alimentada pelo que você realmente usa do Claude, mais o botão *Alimentar*), energia (ele tira cochilos e acorda quando o Claude começa a trabalhar) e carinho (*Acariciar*). O cartão de cuidados abre no botão ♥ da barra mini. O nível cresce com os tokens de saída acumulados. Dá para conversar com ele (offline, sem gastar tokens): pergunte os tokens de hoje, o tempo ativo, o nível ou como ele está.
- **Tokens & uso / Artifacts / Mini & Pets** — painel de tokens (entrada, saída, cache, tempo ativo, gráfico diário, chats que mais usaram e cartão PNG para compartilhar), lista dos Artifacts que o Claude publicou e galeria de pets com arrastar para instalar.
- **Extras do Explorer** — Quick Look com `Espaço`, *Perguntar ao Claude sobre isto* no menu de contexto e suas próprias pastas fixadas na barra lateral.
- **Aba Notas** — notas em Markdown (com nota do dia), prompts salvos e histórico opcional da área de transferência.
- **Aba Dev** — status, diff e commit do git (nunca faz push), portas locais, lembretes e timers, resumo do dia com sequência e conquistas.
- **Captura de tela para o Claude** — `⌃⌥S` captura uma região e abre a pergunta rápida com ela; `⌃⌥N` cria uma nota rápida.
- **Alertas de cota** — avisos em 80% e 95% das janelas de 5 horas e semanal.

Detalhes em [docs/TOOLS.md](docs/TOOLS.md).

## Permissões e aprovação automática

Escolha na engrenagem ▸ *Aprovações*:

| Opção | Comportamento |
| --- | --- |
| Sempre perguntar | Só o seu clique libera. |
| Automático quando o Claude está no modo Auto (**padrão**) | Se a sessão do Claude está em *Auto* ou *Bypass*, o robô aprova por você. Nos outros modos, pergunta. |
| Aprovar sozinho em qualquer modo | O robô aprova em todos os modos. Use com cuidado. |

Mesmo com a aprovação automática, ele pergunta em comandos com cara de perigosos (apagar em massa ou à força, `sudo`, `git push`, `reset --hard`, arquivos de segredos e credenciais, entre outros), na aprovação de planos e nas perguntas do Claude. A lista de padrões perigosos é uma rede de proteção, não uma garantia: leia `hooks/perm.py`.

Você pode criar suas próprias regras de "sempre perguntar" em `~/.claude/buddy/always-ask`: uma expressão regular por linha (linhas com `#` são comentários), comparada com o nome da ferramenta e, no Bash, com o comando. Exemplo: `^mcp__meu_servidor` ou `^kubectl\s`.

## Privacidade

O MahaBuddy não tem servidor, telemetria nem conta própria. Ele lê arquivos que o Claude Code já grava no seu Mac e guarda os próprios dados localmente. O que sai pela rede:

- Os chats que você envia, e uma chamada mínima que atualiza os limites do plano, usam o seu próprio login do Claude Code.
- A letra das músicas vem **desligada**; se ligada, o nome da música e do artista são enviados ao [lrclib.net](https://lrclib.net).
- Ao salvar um link de playlist, o nome é consultado no Spotify.
- Links de música abrem no Spotify ou no navegador, e o ditado usa o reconhecimento de voz da Apple.

## Requisitos

macOS 14+, Claude Code instalado e logado, Xcode Command Line Tools (`xcode-select --install`) e Python 3.

## Instalação a partir do código

```bash
git clone https://github.com/davidmaha/mahabuddy.git
cd mahabuddy
./install.sh --hooks --login
```

- sem flags: compila `/Applications/MahaBuddy.app` e copia os hooks para `~/.claude/buddy/`;
- `--hooks`: registra os hooks em `~/.claude/settings.json` (faz backup antes);
- `--login`: inicia no login.

Para o macOS **não** pedir permissões de novo a cada build, assine com um certificado fixo: `SIGN_ID="Meu Certificado" ./build.sh`. Para a Lixeira, conceda *Acesso total ao disco* ao MahaBuddy.

### Como o MahaBuddy se liga ao Claude Code

O MahaBuddy não substitui o Claude Code: ele se conecta ao que você já tem. É preciso ter o Claude Code instalado e logado antes; o MahaBuddy nunca pede chave de API e usa a sua conta e o seu plano.

1. `./install.sh` compila o app e copia `hook.py` / `perm.py` para `~/.claude/buddy/`.
2. `--hooks` adiciona hooks do Claude Code em `~/.claude/settings.json` (com backup). Eles avisam o buddy quando o Claude começa, termina, precisa de você ou pede permissão.
3. As mensagens enviadas pelo buddy rodam `claude -p --resume ...` no seu Mac, então usam o mesmo Claude Code, login e histórico de chats.
4. A lista de chats e os custos vêm de arquivos que o Claude Code já grava (`~/.claude/projects`).

Sem `--hooks` o app abre e o chat funciona, mas o robô não reage ao que o Claude está fazendo e não há aprovações pelo buddy. Para desconectar, remova as entradas `hook.py` / `perm.py` de `~/.claude/settings.json` (ou restaure o `.mahabuddy-backup`).

Pasta de trabalho padrão: `defaults write app.mahabuddy.MahaBuddy workspace ~/Projects`.

## Limitações

- Mensagens enviadas pelo robô usam `claude -p`; comandos internos como `/model` e `/compact` não funcionam ali (skills funcionam).
- Depende de comportamentos do Claude Code que não são contrato público; pode quebrar em atualizações.
- App não notarizado: compile você mesmo.

Projeto pessoal em fase inicial, sem afiliação com a Anthropic. Licença: [MIT](LICENSE).
