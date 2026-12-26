# Distribuição e notarização

A app distribui-se fora da Mac App Store: precisa de ler pastas de outras apps e de executar o `claude`, o que a sandbox da loja não permite.

## Antes da primeira versão pública

1. Conta Apple Developer (99 USD por ano).
2. Certificado "Developer ID Application" instalado no Porta-chaves.
3. Credenciais de notarização guardadas no Porta-chaves. O comando pede a palavra-passe específica de app:

```bash
xcrun notarytool store-credentials claudemonitor --apple-id "O_TEU_APPLE_ID" --team-id "O_TEU_TEAM_ID"
```

4. Decidir o nome. "Claude" é marca da Anthropic: confirma com um jurista antes de vender uma app chamada ClaudeMonitor.

## Cada versão

```bash
SIGN_IDENTITY="Developer ID Application: NOME (TEAMID)" VERSION=1.0.0 scripts/release.sh
```

O script corre os testes, compila, assina com hardened runtime, notariza, agrafa o comprovativo e cria `dist/ClaudeMonitor-1.0.0.zip`.
Não publica nada.

## Tornar o repositório público

1. Confirma que não há segredos nem dados pessoais: `gitleaks git . --redact`.
2. Torna-o público. A partir daqui, qualquer pessoa pode ver e copiar o código:

```bash
gh repo edit omarcelocosta12/ClaudeMonitor --visibility public --accept-visibility-change-consequences
```

3. Ativa a comunicação privada de falhas, que o `SECURITY.md` usa e que só existe em repositórios públicos:

```bash
gh api -X PUT repos/omarcelocosta12/ClaudeMonitor/private-vulnerability-reporting
```
