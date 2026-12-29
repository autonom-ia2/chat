# As rotas da ligação da caixa WAHA pelo painel. As de DURANTE_A_LIGACAO só existem no navegador de quem está falando e ficam
# fora do catálogo do Guia (Autonomia::Guide::Acoes::ENCANAMENTO); as outras, só fora dos apps conectados.
# Atender, ligar e ouvir ao vivo usam o microfone ou o som do navegador de quem está na tela (#3502, #3509, #3890); espera e
# passagem são passos da mesma ligação (#3512), e a música de espera é um arquivo convertido ali.
module Autonomia::Guide::LigacoesWaha
  DURANTE_A_LIGACAO = [*%w[accept audio_token hold resume passagem].map { |acao| "POST waha_calls/:id/#{acao}" },
                       *%w[aceitar recusar cancelar conectou concluir].map { |acao| "POST waha_calls/:id/passagem/#{acao}" },
                       'POST waha_calls', 'POST waha_calls/desistir', 'PUT waha_calls/musica', 'POST calls/:id/escuta'].freeze
  ACOES = [*DURANTE_A_LIGACAO, *%w[reject terminate resumir agente avisar_admin].map { |acao| "POST waha_calls/:id/#{acao}" },
           'GET waha_calls/:id/colegas', 'GET waha_calls/ativa', 'GET waha_calls/chave', 'PATCH waha_calls/chave',
           'GET waha_calls/musica', 'DELETE waha_calls/musica', 'GET waha_calls/destino', 'PATCH waha_calls/limite',
           'GET calls/agora'].freeze
end
