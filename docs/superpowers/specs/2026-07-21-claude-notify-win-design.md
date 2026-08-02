# Claude Notify (Windows) — Fase 1 — Design

**Data:** 2026-07-21
**Stack:** WinUI 3 (C#/.NET) nativo
**Objetivo:** notificação visual no Windows 11 quando o Claude Code (rodando no VS Code)
termina de responder ou precisa de resposta, com botão para abrir o VS Code no projeto.

---

## 1. Escopo

### Dentro (Fase 1)
- Card único estilizado (terracota `#d97757`, acrílico, cantos ~10px), inspirado no card
  ativo do mockup "Notch Stack".
- Dois estados:
  - `Stop` → 🟢 "Claude terminou"
  - `Notification` → 🟧 "Claude precisa de você" (+ mensagem do hook, se houver)
- Conteúdo: avatar (inicial do projeto), nome do projeto, status, horário, botão "Abrir VS Code".
- Posição: **centralizado horizontalmente, logo acima da barra de tarefas**.
- Dismiss: "terminou" some em ~8s; "precisa de você" fica até clicar.
- Config em `config.json` (posição, timeout, som).

### Fora (fases futuras — NÃO implementar agora)
- Pilha multi-projeto / status de várias sessões.
- Contagem de tokens.
- Botões Aprovar/Negar.
- Injeção de resposta de volta na sessão do Claude Code.

---

## 2. Arquitetura (3 peças isoladas)

1. **`hook-bridge.ps1`** — chamado pelos hooks `Stop` e `Notification` do Claude Code.
   Lê o JSON do hook no stdin, extrai `cwd`/`message`, e grava um arquivo de gatilho.
2. **App WinUI 3** — roda em segundo plano (ícone na bandeja). Observa a pasta de gatilhos
   e mostra o card quando um evento chega.
3. **`config.json`** — preferências do usuário.

---

## 3. Fluxo de dados

```
Claude Code termina/pergunta
  → hook Stop/Notification executa hook-bridge.ps1 (recebe JSON no stdin)
  → grava %TEMP%\claude-notify\<timestamp>.json  { tipo, projeto, cwd, hora, mensagem }
  → App (FileSystemWatcher) detecta o arquivo
  → mostra o card na posição configurada
  → usuário clica "Abrir VS Code" (abre vscode://file/<cwd> e fecha)  OU  some sozinho
  → App apaga o arquivo de gatilho
```

Sem porta de rede (evita firewall). Comunicação hook→app via arquivo.

---

## 4. Componentes

### 4.1 hook-bridge.ps1
- **Entrada:** JSON do hook no stdin (campos usados: `cwd`, `message`, `hook_event_name`).
  Parâmetro `-Tipo` (`Stop` | `Notification`).
- **projeto:** nome da pasta folha do `cwd` (ex.: `...\Controle Despesas` → "Controle Despesas").
- **Saída:** escreve `%TEMP%\claude-notify\<timestamp>.json` com `{ tipo, projeto, cwd, hora, mensagem }`.
- Cria a pasta de gatilhos se não existir. Encoding UTF-8.

### 4.2 App WinUI 3
- **Segundo plano** com ícone na bandeja (menu mínimo: "Sair"; opcional "Abrir pasta de config").
- **FileSystemWatcher** na pasta de gatilhos → ao criar arquivo, lê o JSON e dispara o card.
- **Janela do card:** borderless, always-on-top, sem entrada na barra de tarefas,
  fundo acrílico/mica, cantos ~10px, acento terracota `#d97757`, tema escuro.
- **Posição:** centralizada horizontalmente na work area do monitor principal, ancorada
  na base (logo acima da barra de tarefas), com margem. Calculada em runtime a partir da
  work area (que já exclui a barra).
- **Estados:**
  - `Stop`: indicador verde, título "Claude terminou".
  - `Notification`: indicador terracota, título "Claude precisa de você" + `mensagem` (se houver).
- **Conteúdo:** quadradinho terracota com a inicial do projeto, nome do projeto, status,
  horário, botão "Abrir VS Code".
- **Botão "Abrir VS Code":** abre `vscode://file/<cwd>` e fecha o card.
- **Dismiss:** "terminou" → timer ~8s (configurável); "precisa de você" → só no clique.
- **Concorrência:** se um novo evento chega enquanto um card está visível, o card é
  substituído/atualizado (mostra o mais recente). Debounce de eventos duplicados.

### 4.3 config.json
```json
{
  "posicao": "inferior-centro",
  "timeoutTerminouSeg": 8,
  "som": false
}
```
- `posicao`: por ora fixo em "inferior-centro" (base da tela, centralizado). Estrutura
  já pronta para outros valores no futuro.

---

## 5. Tratamento de erros / bordas
- **cwd ausente no evento:** mostra o card sem nome de projeto e desabilita "Abrir VS Code".
- **`vscode://` falha** (VS Code não instalado/registrado): fallback = abrir a pasta no Explorer.
- **Pasta de gatilhos:** criada tanto pelo hook quanto pelo app (idempotente).
- **Arquivos de gatilho órfãos** (app não estava rodando): ao iniciar, o app limpa gatilhos
  antigos (mais de X min) sem exibir.
- **Múltiplos eventos em rajada:** debounce (~300ms) para não piscar vários cards.

---

## 6. Requisitos de build / execução
- **Build:** .NET 8 SDK + Windows App SDK (WinUI 3). Windows 11.
- **Execução:** o usuário compila e roda o `.exe`. Inicialização automática opcional
  (atalho na pasta Startup) — decisão de instalação, não de código.
- **Limitação conhecida:** é um app de GUI; não é testável no ambiente do assistente —
  quem compila e valida visualmente é o usuário, com passo a passo fornecido.

---

## 7. Configuração dos hooks (`~/.claude/settings.json`, nível usuário)
```jsonc
{
  "hooks": {
    "Stop": [
      { "hooks": [ { "type": "command",
        "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"<caminho>\\hook-bridge.ps1\" -Tipo Stop" } ] }
    ],
    "Notification": [
      { "hooks": [ { "type": "command",
        "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"<caminho>\\hook-bridge.ps1\" -Tipo Notification" } ] }
    ]
  }
}
```
(Sintaxe exata dos hooks a ser confirmada na implementação.)

---

## 8. Fora de escopo / dívida consciente
- Injeção de resposta na sessão exigirá extensão-ponte do VS Code (fase 3).
- "Terminou" dispara sempre — possível refino futuro: só notificar se o VS Code não
  estiver em foco.
