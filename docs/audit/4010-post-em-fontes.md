# O agente sabe em que post a pessoa comentou

Issue: #4010 (épico #4008). Chave: `agente_sabe_de_onde_veio` (#4012), desligada. Sem migration e sem tela.

## Decisões

- **O que vai:** se foi num post ou num anúncio, a hora do privado e a mensagem que o dono escreveu no cuidado ligado. Nunca o texto do
  comentário, id, nem a ficha antiga (`offer`).
- **Por quanto tempo:** 7 dias desde o privado, o prazo em que a resposta da pessoa já volta para a conversa do comentário.
- **Fica fora:** a conversa aberta para a equipe (reclamação, privado recusado), o cuidado pausado ou só no comentário e, no Instagram, o
  "só para quem segue". No Facebook essa entrega é direta, e a mensagem vai. A Lia e quem é próximo do dono já ficavam fora.
- **Quem só recebeu o botão "Quero receber"** também fica fora até o material chegar, mesmo que o dono mude depois para a entrega direta.
- **Regra própria para a mensagem do dono:** o texto é o de hoje, e o dono pode tê-lo mudado depois do privado. O que a pessoa recebeu é o que a
  conversa mostra: o agente não diz que ela recebeu o texto de hoje, reconhece a diferença de preço e só aponta o botão que aparece na mensagem.
- **Mesma chave do anúncio:** ligar a chave numa conta liga os dois casos.

## Validação

- `rubocop` nos arquivos tocados: sem ofensa. O rspec roda só na CI.
- **Sem prova paga.** O texto das regras deste caso não foi medido com o modelo. A prova da #4012 cobre só o anúncio, cujo pedido não mudou.
