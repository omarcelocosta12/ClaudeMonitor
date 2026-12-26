# Segurança

Comunica falhas em privado, em **Security > Report a vulnerability** neste repositório. Não abras uma issue pública.

Não incluas chaves, credenciais nem registos do Claude Code: podem conter texto das tuas conversas.

*Report vulnerabilities privately through **Security > Report a vulnerability**. Never include keys or Claude Code transcripts.*

## O que a app faz

- Lê `~/.claude/projects` e guarda contagens, modelos, datas e custos. Nunca guarda o texto das conversas.
- Executa `claude -p /usage` se ativares os limites. Nunca lê as credenciais do Claude.
- Guarda a chave de administração, se a adicionares, no Porta-chaves do macOS e envia-a só a `api.anthropic.com`.
