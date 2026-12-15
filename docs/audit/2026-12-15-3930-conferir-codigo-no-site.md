# Conferir o código do chat no site (#3930)

## Contexto

Quando o chat não aparecia, a tela de conectar o site só dizia "Ainda não vimos o chat". Agora o servidor abre a página do canal e a tela diz o que ele viu, sempre com um passo.

## Decisões

- **O navegador vale mais que o servidor.** Se o chat apareceu em algum navegador, não há diagnóstico.
- **Não achar não prova que falta.** Um código posto pelo Google Tag Manager só existe depois que a página roda. A tela nunca afirma que o código falta.
- **O endereço é sempre o gravado no canal.** A API não aceita endereço e devolve só o estado.
- **Rede interna recusada em cada salto**, também na instalação com `SAFE_FETCH_ALLOW_PRIVATE_NETWORK` ligado. Portas 80 e 443, só HTML, 3 redirecionamentos, 3 MB, 15 segundos ao todo.
- **"Código de outro canal" só com um token escrito na página.** Com o token vindo de uma variável, a resposta é "não achamos".
- **Limites:** 10 conferências por canal e 30 por conta a cada 10 minutos.
- **Segunda vez com o código na página:** a tela oferece ajuda, em vez de repetir "abra o site".

## Validação local

- Vitest dos arquivos da tela: 78 testes passaram. Antes da última correção, com a API e o "No seu site": 109.
- ESLint sem erros, RuboCop sem ocorrências, `check-fork-i18n` em dia.
- A leitura da página foi exercitada em Ruby puro com páginas de exemplo. O RSpec roda na CI.
- Telas medidas no navegador a 390 e 1440 px: título e botões alinhados, sem rolagem lateral, sem erro no console.
- Revisões: Codex, `/code-review` e diretor de arte.

## Fora desta entrega

- Página em UTF-16, resposta parcial (206) e código em comentário de JavaScript.
