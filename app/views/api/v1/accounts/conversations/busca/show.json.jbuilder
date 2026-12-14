# #3408 — a mesma mensagem da busca da lista (quem mandou, quando, o texto e o do áudio).
# #3637: e o que se falou na ligação, quando a mensagem é uma ligação (a tela mostra o trecho com a palavra achada).
json.payload @mensagens do |message|
  json.partial! 'api/v1/accounts/busca_da_lista/mensagem', message: message
  json.texto_da_ligacao Waha::Ligacoes::Leitura.texto_falado(message.try(:call))
end
json.tem_mais @tem_mais
