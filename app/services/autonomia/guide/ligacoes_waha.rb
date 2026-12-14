# As rotas da ligação da caixa WAHA pelo painel ficam fora do catálogo do Guia (Autonomia::Guide::Acoes::FORA_DO_GUIA).
# #3502: atender precisa do microfone de quem está na tela, e a chave reinicia a sessão do WhatsApp da caixa: as duas
# ficam com a pessoa, na tela. #3512: espera e passagem acontecem durante a ligação, no cartão, e a música de espera é
# um arquivo convertido no navegador: também só na tela. #3508: "Tentar de novo" o resumo gasta a IA paga da conta,
# então também só pelo botão da ligação. #3509: ligar para o cliente também abre o microfone de quem está na tela; o
# limite da caixa fica na aba dela. #3564: cancelar antes de ligar é o botão do cartão dessa mesma ligação. #3530: "Passar
# para Bia" entrega a ligação que está tocando à agente de IA, e "Avisar o administrador", na linha da ligação que a
# agente não pôde atender: também só na tela. #3890: ouvir ao vivo toca o som no navegador de quem está na tela, e a
# faixa "Em ligação agora" é a alimentação dessa tela; as duas ficam fora do Guia.
module Autonomia::Guide::LigacoesWaha
  ACOES = [*%w[accept reject terminate audio_token resumir hold resume passagem agente avisar_admin].map { |acao| "POST waha_calls/:id/#{acao}" },
           *%w[aceitar recusar cancelar conectou concluir].map { |acao| "POST waha_calls/:id/passagem/#{acao}" },
           'GET waha_calls/:id/colegas', 'GET waha_calls/ativa', 'GET waha_calls/chave', 'PATCH waha_calls/chave',
           'GET waha_calls/musica', 'PUT waha_calls/musica', 'DELETE waha_calls/musica',
           'POST waha_calls', 'POST waha_calls/desistir', 'GET waha_calls/destino', 'PATCH waha_calls/limite',
           'GET calls/agora', 'POST calls/:id/escuta'].freeze
end
