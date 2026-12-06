# #3408 — a mesma mensagem da busca da lista (quem mandou, quando, o texto e o do áudio).
json.payload @mensagens, partial: 'api/v1/accounts/busca_da_lista/mensagem', as: :message
json.tem_mais @tem_mais
