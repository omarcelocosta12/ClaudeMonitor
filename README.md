# ClaudeMonitor

App nativa para a barra de menus do macOS que mostra o uso do Claude e do Claude Code: o que resta da sessão e da semana, tokens,
histórico e custo estimado. Os dados ficam no teu Mac.

*Native macOS menu bar app for Claude and Claude Code usage: session and weekly limits, tokens, history and estimated cost.
Local-first, no telemetry. The interface is in European Portuguese.*

<img src="docs/popover.png" width="372" alt="Popover com os limites de sessão e semana, gráfico de tokens e custos. Dados de demonstração.">

*Imagem com dados de demonstração.*

> Projeto independente, sem ligação à Anthropic. "Claude" é uma marca da Anthropic.

Requer macOS 15 ou posterior.

## Instalar a partir do código

Precisa das Command Line Tools da Apple (`xcode-select --install`). Não precisa do Xcode.

```bash
scripts/build-app.sh
```

A app fica em `dist/ClaudeMonitor.app`. Move-a para Aplicações e abre-a. Aparece só na barra de menus.

Para ver os limites de sessão e semana precisas do [Claude Code](https://code.claude.com/docs) com sessão iniciada na tua subscrição:

```bash
claude auth login
```

Depois carrega em **Ativar** no popover. O resto funciona sem isto.

## De onde vêm os números

| Dado | Fonte | O que é preciso |
|---|---|---|
| Tokens do Claude Code | `~/.claude/projects` | Nada |
| Sessão e semana do Claude | `claude -p /usage` do Claude Code instalado | Ativar na app e ter sessão iniciada no Claude Code |
| Uso e custo faturado da Anthropic | Usage and Cost API | Chave de administração |

A percentagem de contexto não aparece, porque os registos não dizem o tamanho da janela.

**Estimado e faturado são coisas diferentes.** O estimado multiplica os tokens do Claude Code pelo preço de tabela da API. Numa
subscrição não é o que se paga. O faturado é o valor que a API do fornecedor comunica. A app nunca os soma.

## Privacidade

- A base de dados guarda contagens, modelos, custos e limites. Nunca guarda texto das conversas.
- A app não lê nem guarda as credenciais do Claude. Os limites são pedidos pelo próprio Claude Code, com a sessão que lá tens.
- A chave de administração é opcional e fica no Porta-chaves do macOS. Só com ela a app contacta `api.anthropic.com`.
- A app não corre em sandbox: precisa de ler `~/.claude` e de executar o `claude`.
- Não há telemetria.
- Os dados estão em `~/Library/Application Support/ClaudeMonitor`. Apagam-se em Definições > Dados.

## Desenvolvimento

```bash
swift test
```

```bash
swift run UIPreview previews
```

O segundo comando gera capturas de todos os ecrãs e estados com dados fictícios. `swift run UIPreview --live` importa o histórico real
para uma base temporária e imprime os totais.

- `Sources/MonitorCore`: modelos, armazenamento e um adaptador por fonte (`UsageAdapter`).
- `Sources/MonitorUI`: tema, componentes, popover, análise e definições.
- `Sources/ClaudeMonitor`: a app.

### Manutenção

- **Preços:** tabela em `ClaudePricing.swift`, com fonte e data. Ao mudar um preço, muda também `version`: as estimativas guardadas são recalculadas.
- **Formatos locais:** os registos do Claude Code não são uma API estável. Se mudarem, o adaptador precisa de revisão.
- **`usage_report`:** a Anthropic marca-o como experimental.

## Publicar

Ver [docs/distribution.md](docs/distribution.md).

## Segurança

Para comunicar uma falha, vê [SECURITY.md](SECURITY.md).

## Licença

MIT, ver [LICENSE](LICENSE). A GRDB.swift também é MIT. Os ícones são SF Symbols, permitidos em apps para plataformas Apple. O ícone da app
foi desenhado para este projeto.
