# Aviso no sino: o chat está no ar (#3931)

## Contexto

Quem manda o código do chat para outra pessoa colar não ficava sabendo quando ele começava a funcionar. Agora o sino avisa uma vez, na primeira visita vinda do site do próprio canal.

## Decisões

- **Um aviso por canal.** A marca `site_aviso_no_ar_em` é gravada por um UPDATE condicional, na mesma transação dos avisos.
- **Só para quem cuida dos canais**, só no painel, sem e-mail nem push.
- **Só com a flag `conectar_site_novo`.** Sem ela, o canal é marcado e ninguém é avisado.
- **Canais criados antes de 15/12/2026 são marcados na migration**, porque podem estar no ar há meses. Um canal novo já visto não é marcado: a visita pode ter sido no site de teste.
- **Os avisos são apagados depois do canal, na mesma transação**, para não sobrar aviso sem canal.

## Voltar a versão

A versão anterior não sabe ler o aviso: quem recebeu um fica sem conseguir abrir a lista do sino. Antes de voltar, apagar os avisos do tipo 20 (`site_no_ar`), com aprovação do Rodrigo, porque é escrita em produção. A flag só deve ser ligada em mais contas quando a versão de volta já conhecer o aviso.

## Validação local

- RuboCop sem ocorrências e `check-fork-i18n` em dia. O RSpec roda na CI.
- O cartão do sino foi fotografado a 360 px, nos dois temas, ao lado dos avisos que já existiam.
- Revisões: Codex, `/code-review` e diretor de arte.

## Fora desta entrega

- Uma aba aberta antes do deploy marca todos os avisos como lidos ao tocar no aviso novo. A regra do servidor para ator desconhecido já era essa.
- Quem tem só `inbox_manage` na função recebe o aviso, mas não tem acesso ao sino.
- Quem perde o acesso aos canais continua vendo um aviso já recebido.
